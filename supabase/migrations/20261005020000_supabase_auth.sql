-- Native Supabase Auth only. Historical deployed migrations stay unchanged.
-- Refuse to reinterpret Firebase account IDs; this is an EMPTY-account cutover,
-- not a balance reset or a user-data migration.
alter table app_private.settings add column if not exists auth_backend text
  not null default 'firebase';
alter table app_private.settings add column if not exists supabase_auth_issuer text
  not null default 'https://grapqkyuuphipnrzbrck.supabase.co/auth/v1';

do $$
declare backend text; previous_project text;
begin
  lock table public.profiles, public.vehicles, public.fuel_transactions,
    public.reward_accounts, public.reward_ledger, public.monthly_progress,
    public.fuel_passports, public.redemptions in share mode;
  select auth_backend, firebase_project_id into backend, previous_project
    from app_private.settings where singleton for update;
  if not found then raise exception 'Auth settings missing; operator review required'; end if;
  if backend = 'supabase' then return; end if;
  if backend <> 'firebase' or previous_project <> 'fuel-stat-ba651' then
    raise exception 'Unexpected prior auth configuration; operator review required';
  end if;
  if exists(select 1 from public.profiles)
    or exists(select 1 from public.vehicles)
    or exists(select 1 from public.fuel_transactions)
    or exists(select 1 from public.reward_accounts)
    or exists(select 1 from public.reward_ledger)
    or exists(select 1 from public.monthly_progress)
    or exists(select 1 from public.fuel_passports)
    or exists(select 1 from public.redemptions) then
    raise exception 'Existing user data requires an audited Supabase identity migration';
  end if;
  update app_private.settings set auth_backend='supabase' where singleton;
end $$;
alter table app_private.settings alter column auth_backend set default 'supabase';

create or replace function app_private.user_id() returns text language sql stable
security definer set search_path='' as $$
  select case when s.auth_backend='supabase'
    and auth.jwt()->>'role'='authenticated'
    and auth.jwt()->>'iss'=s.supabase_auth_issuer
    and auth.jwt()->>'aud'='authenticated'
    and coalesce((auth.jwt()->>'is_anonymous')::boolean,false)=false
    and exists(select 1 from auth.users u where u.id::text=auth.jwt()->>'sub')
    then auth.jwt()->>'sub' end
  from app_private.settings s where singleton
$$;
create or replace function public.current_user_id() returns text language sql stable
security definer set search_path='' as $$ select app_private.user_id() $$;
revoke all on function public.current_user_id() from public,anon;
grant execute on function public.current_user_id() to authenticated;

-- Recreate exactly the existing ownership/catalogue/financial RLS rules, with
-- native Supabase identity replacing the old issuer/audience bridge.
do $$ declare p record; begin
  for p in select tablename, policyname from pg_policies where schemaname='public'
    and tablename=any(array['profiles','vehicles','stations','fuel_transactions',
      'reward_accounts','reward_ledger','monthly_progress','fuel_passports',
      'rewards','redemptions']) loop
    execute format('drop policy %I on public.%I',p.policyname,p.tablename);
  end loop;
end $$;

do $$ declare t text; begin
  foreach t in array array['profiles','vehicles','stations','fuel_transactions','reward_accounts','reward_ledger','monthly_progress','fuel_passports','rewards','redemptions'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from public, anon, authenticated',t);
    execute format('grant select on public.%I to authenticated',t);
    execute format('create policy native_auth_only on public.%I as restrictive to authenticated using ((select public.current_user_id()) is not null) with check ((select public.current_user_id()) is not null)',t);
  end loop;
end $$;
create policy own_profile_read on public.profiles for select to authenticated using(user_id=(select public.current_user_id()));
create policy own_profile_insert on public.profiles for insert to authenticated with check(user_id=(select public.current_user_id()) and email=coalesce(auth.jwt()->>'email',''));
create policy own_profile_update on public.profiles for update to authenticated using(user_id=(select public.current_user_id())) with check(user_id=(select public.current_user_id()));
grant insert(user_id,display_name,email,photo_url,phone_number),update(display_name,photo_url,phone_number) on public.profiles to authenticated;
create policy own_vehicle_read on public.vehicles for select to authenticated using(user_id=(select public.current_user_id()));
create policy own_vehicle_insert on public.vehicles for insert to authenticated with check(user_id=(select public.current_user_id()));
create policy own_vehicle_update on public.vehicles for update to authenticated using(user_id=(select public.current_user_id())) with check(user_id=(select public.current_user_id()));
create policy own_vehicle_delete on public.vehicles for delete to authenticated using(user_id=(select public.current_user_id()));
grant insert(id,user_id,nickname,registration_number,vehicle_type,fuel_type),update(nickname,registration_number,vehicle_type,fuel_type),delete on public.vehicles to authenticated;
create policy active_station_read on public.stations for select to authenticated using(active);
create policy active_reward_read on public.rewards for select to authenticated using(active);
create policy own_fuel_read on public.fuel_transactions for select to authenticated using(user_id=(select public.current_user_id()));
create policy own_pending_insert on public.fuel_transactions for insert to authenticated with check(
  user_id=(select public.current_user_id()) and status='pending' and points_earned=0 and verified_at is null
  and verification_method is null and reward_contribution is null and processed_at is null
  and exists(select 1 from public.vehicles v where v.id=vehicle_id and v.user_id=(select public.current_user_id()))
);
grant insert(id,user_id,vehicle_id,station_id,fuel_type,amount_paise,quantity_ml,price_per_litre_paise) on public.fuel_transactions to authenticated;
do $$ declare t text; begin
  foreach t in array array['reward_accounts','reward_ledger','monthly_progress','fuel_passports','redemptions'] loop
    execute format('create policy owner_read on public.%I for select to authenticated using(user_id=(select public.current_user_id()))',t);
  end loop;
end $$;
revoke all on all functions in schema app_private from public,anon,authenticated;

create or replace function app_private.require_uid() returns text language plpgsql
stable security definer set search_path='' as $$
declare u text:=app_private.user_id(); begin
  if u is null then raise exception 'UNAUTHENTICATED' using errcode='28000'; end if;
  return u;
end $$;

-- Only server-managed app_metadata can authorize a trusted operator.
-- Google/user_metadata cannot self-grant verifier privileges.
create or replace function public.reverse_fuel_transaction(p_transaction_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare operator_id text:=app_private.require_uid(); f public.fuel_transactions%rowtype; a public.reward_accounts%rowtype;
  c jsonb; y integer; m integer; earned bigint; begin
  if coalesce((auth.jwt()->'app_metadata'->>'fuelVerifier')::boolean,false) is not true then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  select * into f from public.fuel_transactions where id=p_transaction_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if f.status='reversed' then return jsonb_build_object('result','already_reversed'); end if;
  if f.status<>'verified' or f.processor_version is distinct from 1 then raise exception 'INVALID_STATE'; end if;
  c:=f.reward_contribution; y:=(c->>'year')::integer; m:=(c->>'month')::integer; earned:=(c->>'points')::bigint;
  if c is null or c->>'user_id' is distinct from f.user_id or (c->>'amount_paise')::bigint is distinct from f.amount_paise
    or (c->>'quantity_ml')::bigint is distinct from f.quantity_ml or earned is distinct from f.points_earned
    or earned is distinct from app_private.points_for_spend(f.amount_paise)
    or y is distinct from extract(year from f.created_at at time zone 'Asia/Kolkata')::integer
    or m is distinct from extract(month from f.created_at at time zone 'Asia/Kolkata')::integer
    then raise exception 'RECONCILIATION_REQUIRED'; end if;
  select * into a from public.reward_accounts where user_id=f.user_id for update;
  if not found or a.available_points<earned or a.lifetime_points<earned then raise exception 'RECONCILIATION_REQUIRED'; end if;
  if not exists(select 1 from public.reward_ledger where user_id=f.user_id and transaction_id=f.id and type='fuelEarn' and points=earned)
    or exists(select 1 from public.reward_ledger where transaction_id=f.id and type='reversal') then raise exception 'RECONCILIATION_REQUIRED'; end if;
  update public.monthly_progress set fuel_spend_paise=fuel_spend_paise-f.amount_paise,fuel_quantity_ml=fuel_quantity_ml-f.quantity_ml,
    verified_refills=verified_refills-1,verified_partner_refills=verified_partner_refills-1
    where user_id=f.user_id and year=y and month=m;
  if not found then raise exception 'RECONCILIATION_REQUIRED'; end if;
  insert into public.reward_ledger(user_id,transaction_id,type,points,reason) values(f.user_id,f.id,'reversal',-earned,'Reversed partner fuel refill');
  update public.reward_accounts set available_points=available_points-earned,lifetime_points=lifetime_points-earned,updated_at=now() where user_id=f.user_id;
  perform app_private.refresh_mission(f.user_id,y,m);
  update public.fuel_transactions set status='reversed',reversed_at=now(),processed_at=now() where id=f.id;
  return jsonb_build_object('result','reversed','operator_id',operator_id);
end $$;


drop function if exists public.current_firebase_uid();
drop function if exists app_private.firebase_uid();
revoke all on all functions in schema app_private from public,anon,authenticated;
