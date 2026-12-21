create function app_private.require_uid() returns text language plpgsql stable security definer set search_path='' as $$
declare u text:=app_private.firebase_uid(); begin
  if u is null then raise exception 'UNAUTHENTICATED' using errcode='28000'; end if; return u;
end $$;
create function app_private.points_for_spend(p_amount bigint) returns bigint language sql immutable set search_path='' as $$
  select p_amount/1000
$$;
create function app_private.tier_for(p_stamps integer) returns text language sql immutable set search_path='' as $$
  select case when p_stamps>=12 then 'platinum' when p_stamps>=6 then 'gold' when p_stamps>=3 then 'silver' else 'bronze' end
$$;
create function app_private.profile_account() returns trigger language plpgsql security definer set search_path='' as $$
begin insert into public.reward_accounts(user_id) values(new.user_id) on conflict do nothing; return new; end $$;
create trigger initialize_reward_account after insert on public.profiles for each row execute function app_private.profile_account();
create function public.bootstrap_profile(p_display_name text,p_photo_url text default null,p_phone_number text default null)
returns void language plpgsql security definer set search_path='' as $$
declare u text:=app_private.require_uid(); begin
  insert into public.profiles(user_id,display_name,email,photo_url,phone_number)
    values(u,coalesce(p_display_name,''),coalesce(auth.jwt()->>'email',''),p_photo_url,p_phone_number) on conflict do nothing;
  if not exists(select 1 from public.reward_accounts where user_id=u) and (
      exists(select 1 from public.reward_ledger where user_id=u) or
      exists(select 1 from public.fuel_transactions where user_id=u and status in ('verified','reversed')) or
      exists(select 1 from public.monthly_progress where user_id=u) or
      exists(select 1 from public.fuel_passports where user_id=u) or
      exists(select 1 from public.redemptions where user_id=u)) then
    raise exception 'RECONCILIATION_REQUIRED';
  end if;
  insert into public.reward_accounts(user_id) values(u) on conflict do nothing;
end $$;

-- Callers lock reward_accounts first, serializing every financial operation for
-- that user. Month/passport writes follow that same order. No client can call this.
create function app_private.refresh_mission(p_uid text,p_year integer,p_month integer) returns void
language plpgsql security definer set search_path='' as $$
declare mission boolean; n integer; current_year integer:=extract(year from now() at time zone 'Asia/Kolkata'); begin
  update public.monthly_progress set
    first_refill_completed=verified_partner_refills>=1, second_refill_completed=verified_partner_refills>=2,
    verified_refill_completed=verified_refills>=1, litres_target_completed=fuel_quantity_ml>=30000,
    mission_completed=verified_partner_refills>=2 and verified_refills>=1 and fuel_quantity_ml>=30000,
    stamp_awarded=verified_partner_refills>=2 and verified_refills>=1 and fuel_quantity_ml>=30000, updated_at=now()
    where user_id=p_uid and year=p_year and month=p_month returning mission_completed into mission;
  if not found then raise exception 'RECONCILIATION_REQUIRED'; end if;
  insert into public.fuel_passports(user_id,year) values(p_uid,p_year) on conflict do nothing;
  update public.fuel_passports f set completed_months=array(
      select distinct x from unnest(f.completed_months || case when mission then array[p_month] else '{}'::integer[] end) x
      where mission or x<>p_month order by x
    ),updated_at=now() where user_id=p_uid and year=p_year;
  update public.fuel_passports set total_stamps=cardinality(completed_months),
    annual_reward_unlocked=cardinality(completed_months)=12 where user_id=p_uid and year=p_year;
  select cardinality(completed_months) into n from public.fuel_passports where user_id=p_uid and year=current_year;
  n:=coalesce(n,0);
  update public.reward_accounts set current_tier=app_private.tier_for(n),stamps_completed=n,tier_year=current_year,updated_at=now() where user_id=p_uid;
end $$;

create function app_private.process_fuel(p_id uuid) returns text language plpgsql security definer set search_path='' as $$
declare f public.fuel_transactions%rowtype; v public.vehicles%rowtype; s public.stations%rowtype;
  price bigint; reason text; earned bigint; y integer; m integer; dev boolean;
begin
  select * into f from public.fuel_transactions where id=p_id for update;
  if not found then return 'not_found'; end if;
  if f.status<>'pending' then return 'already_processed'; end if;
  if not exists(select 1 from public.profiles where user_id=f.user_id) then reason:='INVALID_USER'; end if;
  select * into v from public.vehicles where id=f.vehicle_id;
  if v.id is null or v.user_id<>f.user_id then reason:='INVALID_VEHICLE'; end if;
  select * into s from public.stations where id=f.station_id;
  if s.id is null or not s.active then reason:='INVALID_STATION';
  elsif not s.is_partner then reason:='NOT_PARTNER'; end if;
  price:=case when f.fuel_type='petrol' then s.petrol_price_paise when f.fuel_type='diesel' then s.diesel_price_paise end;
  if f.fuel_type not in ('petrol','diesel') or f.fuel_type<>v.fuel_type or price is null or price<=0
    or (s.supported_fuel_types is not null and not f.fuel_type=any(s.supported_fuel_types)) then reason:=coalesce(reason,'UNSUPPORTED_FUEL'); end if;
  if f.amount_paise<=0 then reason:=coalesce(reason,'INVALID_AMOUNT'); end if;
  if f.quantity_ml<=0 then reason:=coalesce(reason,'INVALID_QUANTITY'); end if;
  if f.price_per_litre_paise<>price or f.price_per_litre_paise<=0 then reason:=coalesce(reason,'PRICE_MISMATCH'); end if;
  if abs(f.amount_paise::numeric*1000-f.quantity_ml::numeric*f.price_per_litre_paise)>f.price_per_litre_paise then reason:=coalesce(reason,'INVALID_QUANTITY'); end if;
  if f.created_at>now()+interval '1 minute' or f.created_at<'1970-01-01'::timestamptz then reason:=coalesce(reason,'INVALID_TIMESTAMP'); end if;
  if f.points_earned<>0 or f.verified_at is not null or f.reward_contribution is not null or f.verification_method is not null then reason:=coalesce(reason,'INVALID_TRANSACTION'); end if;
  if reason is not null then
    update public.fuel_transactions set status='rejected',points_earned=0,rejection_code=reason,processed_at=now() where id=p_id;
    return 'rejected';
  end if;
  select development_verification_enabled into dev from app_private.settings where singleton;
  if not dev then return 'deferred'; end if; -- Production evidence verifier is intentionally not implemented.
  perform 1 from public.reward_accounts where user_id=f.user_id for update;
  if not found or exists(select 1 from public.reward_ledger where transaction_id=p_id and type='fuelEarn') then raise exception 'RECONCILIATION_REQUIRED'; end if;
  earned:=app_private.points_for_spend(f.amount_paise);
  y:=extract(year from f.created_at at time zone 'Asia/Kolkata'); m:=extract(month from f.created_at at time zone 'Asia/Kolkata');
  insert into public.reward_ledger(user_id,transaction_id,type,points,reason) values(f.user_id,p_id,'fuelEarn',earned,'Verified partner fuel refill · DEVELOPMENT VERIFICATION');
  update public.reward_accounts set available_points=available_points+earned,lifetime_points=lifetime_points+earned,updated_at=now() where user_id=f.user_id;
  insert into public.monthly_progress(user_id,year,month,fuel_spend_paise,fuel_quantity_ml,verified_refills,verified_partner_refills)
    values(f.user_id,y,m,f.amount_paise,f.quantity_ml,1,1)
    on conflict(user_id,year,month) do update set
      fuel_spend_paise=public.monthly_progress.fuel_spend_paise+excluded.fuel_spend_paise,
      fuel_quantity_ml=public.monthly_progress.fuel_quantity_ml+excluded.fuel_quantity_ml,
      verified_refills=public.monthly_progress.verified_refills+1,
      verified_partner_refills=public.monthly_progress.verified_partner_refills+1;
  perform app_private.refresh_mission(f.user_id,y,m);
  update public.fuel_transactions set status='verified',points_earned=earned,verified_at=now(),processed_at=now(),
    verification_method='development_structural',processor_version=1,
    reward_contribution=jsonb_build_object('user_id',f.user_id,'amount_paise',f.amount_paise,'quantity_ml',f.quantity_ml,'points',earned,'year',y,'month',m)
    where id=p_id;
  return 'verified';
end $$;
create function app_private.on_fuel_created() returns trigger language plpgsql security definer set search_path='' as $$
begin perform app_private.process_fuel(new.id); return new; end $$;
create trigger process_pending_fuel after insert on public.fuel_transactions for each row execute function app_private.on_fuel_created();

-- An operational replay boundary for already-existing pending rows. Only the
-- trusted service role can call it; there is no client verification endpoint.
create function public.process_pending_fuel_transaction(p_transaction_id uuid) returns text language sql security definer set search_path='' as $$
  select app_private.process_fuel(p_transaction_id)
$$;

create function public.redeem_reward(p_reward_id uuid,p_request_id text) returns jsonb language plpgsql security definer set search_path='' as $$
declare u text:=app_private.require_uid(); a public.reward_accounts%rowtype; r public.rewards%rowtype; d public.redemptions%rowtype; begin
  if p_request_id is null or p_request_id !~ '^[A-Za-z0-9_-]{16,128}$' then raise exception 'INVALID_REQUEST'; end if;
  select * into a from public.reward_accounts where user_id=u for update;
  if not found then raise exception 'RECONCILIATION_REQUIRED'; end if;
  select * into d from public.redemptions where user_id=u and request_id=p_request_id;
  if found then
    if d.reward_id<>p_reward_id then raise exception 'REQUEST_CONFLICT'; end if;
    if not exists(select 1 from public.reward_ledger where redemption_id=d.id and user_id=u and type='rewardRedeem' and points=-d.points_spent) then raise exception 'RECONCILIATION_REQUIRED'; end if;
    return jsonb_build_object('redemption_id',d.id,'status',d.status,'already_processed',true);
  end if;
  select * into r from public.rewards where id=p_reward_id;
  if not found or not r.active then raise exception 'INACTIVE_REWARD'; end if;
  if r.points_cost<=0 then raise exception 'RECONCILIATION_REQUIRED'; end if;
  if a.available_points<r.points_cost then raise exception 'INSUFFICIENT_POINTS'; end if;
  insert into public.redemptions(user_id,reward_id,points_spent,request_id) values(u,p_reward_id,r.points_cost,p_request_id) returning * into d;
  insert into public.reward_ledger(user_id,redemption_id,type,points,reason) values(u,d.id,'rewardRedeem',-r.points_cost,'Reward redemption request');
  update public.reward_accounts set available_points=available_points-r.points_cost,updated_at=now() where user_id=u;
  return jsonb_build_object('redemption_id',d.id,'status','pending','already_processed',false);
end $$;

create function public.reverse_fuel_transaction(p_transaction_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare operator_id text:=app_private.require_uid(); f public.fuel_transactions%rowtype; a public.reward_accounts%rowtype;
  c jsonb; y integer; m integer; earned bigint; begin
  if coalesce((auth.jwt()->>'fuelVerifier')::boolean,false) is not true then raise exception 'FORBIDDEN' using errcode='42501'; end if;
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

-- Deny implicit PUBLIC execute on every trusted entry point/helper.
revoke all on all functions in schema app_private from public,anon,authenticated;
revoke all on function public.bootstrap_profile(text,text,text),public.redeem_reward(uuid,text),public.reverse_fuel_transaction(uuid),public.process_pending_fuel_transaction(uuid) from public,anon,authenticated;
grant execute on function public.bootstrap_profile(text,text,text),public.redeem_reward(uuid,text),public.reverse_fuel_transaction(uuid) to authenticated;
grant execute on function public.process_pending_fuel_transaction(uuid) to service_role;

-- Enable only our application tables if this database has Supabase Realtime.
do $$ declare t text; begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    -- Realtime DELETE payloads are not protected by row ownership RLS. Never
    -- broadcast private Firebase subjects/IDs on deletes. Do not silently change
    -- another application's shared publication; require operator review instead.
    if exists(select 1 from pg_publication where pubname='supabase_realtime' and puballtables)
      or exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and
        (schemaname<>'public' or tablename not in ('profiles','vehicles','stations','fuel_transactions','reward_accounts','reward_ledger','monthly_progress','fuel_passports','rewards','redemptions'))) then
      raise exception 'Shared Realtime publication requires operator review';
    end if;
    alter publication supabase_realtime set (publish='insert, update');
    foreach t in array array['profiles','vehicles','stations','fuel_transactions','reward_accounts','reward_ledger','monthly_progress','fuel_passports','rewards','redemptions'] loop
      if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
        execute format('alter publication supabase_realtime add table public.%I',t);
      end if;
    end loop;
  end if;
end $$;
