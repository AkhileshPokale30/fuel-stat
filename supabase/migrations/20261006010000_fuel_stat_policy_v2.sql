-- Fuel Stat policy v2. Do not silently convert earned production data.
-- Reconcile duplicate vehicles and audit/backfill legacy rewards before applying
-- this migration to a populated program. All guards run before schema changes.
do $$ begin
  if exists(select 1 from public.vehicles group by user_id having count(*)>1) then
    raise exception 'Fuel Stat requires audited resolution of duplicate vehicles';
  end if;
  if exists(select 1 from public.monthly_progress) or exists(select 1 from public.fuel_passports)
    or exists(select 1 from public.reward_ledger)
    or exists(select 1 from public.fuel_transactions where status in ('verified','reversed'))
    or exists(select 1 from public.reward_accounts where available_points<>0 or lifetime_points<>0 or stamps_completed<>0) then
    raise exception 'Fuel Stat policy v2 requires an audited legacy reward migration';
  end if;
end $$;

-- Vehicle ownership/optional metadata is the independently deployable preceding
-- 20261006005000_single_vehicle_metadata migration; do not gate vehicle saves on
-- the separate legacy reward-policy cutover below.
alter table public.monthly_progress add column spend_target_completed boolean not null default false,
  add column policy_version integer not null default 2 check(policy_version=2);
-- verified_refill_completed remains a legacy diagnostic field, not an objective.

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  user_id text not null references public.profiles(user_id),
  vehicle_id uuid not null, station_id uuid not null references public.stations(id),
  amount_paise bigint not null check(amount_paise between 10000 and 1000000),
  provider text not null check(length(provider) between 1 and 64),
  provider_reference text check(length(provider_reference)<=256),
  status text not null default 'created' check(status in ('created','processing','succeeded','failed','refunded')),
  created_at timestamptz not null default now(), completed_at timestamptz,
  unique(id,user_id), unique(provider,provider_reference),
  foreign key(vehicle_id,user_id) references public.vehicles(id,user_id)
);
create index payments_user_created on public.payments(user_id,created_at desc);
alter table public.payments enable row level security;
revoke all on public.payments from public,anon,authenticated;
grant select on public.payments to authenticated;
grant select,insert,update on public.payments to service_role;
create policy native_auth_only on public.payments as restrictive to authenticated
  using ((select public.current_user_id()) is not null);
create policy own_payment_read on public.payments for select to authenticated
  using(user_id=(select public.current_user_id()));
-- Only trusted provider/webhook services can create or advance payments.
-- No client may assert payment success or provide payment credentials here.
alter table public.fuel_transactions add column payment_id uuid,
  add constraint fuel_payment_owner foreign key(payment_id,user_id) references public.payments(id,user_id),
  add constraint fuel_one_transaction_per_payment unique(payment_id);
grant insert(payment_id) on public.fuel_transactions to authenticated;
create policy valid_payment_claim on public.fuel_transactions as restrictive for insert to authenticated
  with check(payment_id is null or exists(select 1 from public.payments p
    where p.id=payment_id and p.user_id=(select public.current_user_id())
    and p.vehicle_id=fuel_transactions.vehicle_id and p.station_id=fuel_transactions.station_id
    and p.amount_paise=fuel_transactions.amount_paise and p.status='succeeded'));

alter table public.reward_ledger drop constraint reward_ledger_type_check, drop constraint reward_ledger_check;
alter table public.reward_ledger add constraint reward_ledger_type_check
  check(type in ('fuelEarn','rewardRedeem','reversal','manualAdjustment','referral','bonus','missionBonus','adjustment')),
  add constraint reward_ledger_check check(
    (type='fuelEarn' and transaction_id is not null and redemption_id is null and points>0) or
    (type='reversal' and transaction_id is not null and redemption_id is null and points<0) or
    (type='rewardRedeem' and redemption_id is not null and transaction_id is null and points<0) or
    type in ('manualAdjustment','referral','bonus','missionBonus','adjustment'));

create function app_private.tier_multiplier(p_tier text) returns integer
language sql immutable set search_path='' as $$
  select case p_tier when 'silver' then 11000 when 'gold' then 12500 when 'platinum' then 15000 else 10000 end
$$;
create function app_private.points_for_spend(p_amount bigint,p_multiplier integer) returns bigint
language plpgsql immutable set search_path='' as $$ begin
  if p_amount<0 or p_multiplier is null or p_multiplier not in (10000,11000,12500,15000) then
    raise exception 'INVALID_REWARD_INPUT';
  end if;
  -- Base points floor first; numeric multiplication avoids bigint overflow.
  return floor((p_amount/1000)::numeric*p_multiplier/10000)::bigint;
end $$;

create or replace function app_private.refresh_mission(p_uid text,p_year integer,p_month integer) returns void
language plpgsql security definer set search_path='' as $$
declare mission boolean; n integer; current_year integer:=extract(year from now() at time zone 'Asia/Kolkata'); begin
  update public.monthly_progress set
    first_refill_completed=verified_partner_refills>=1, second_refill_completed=verified_partner_refills>=2,
    verified_refill_completed=verified_refills>=1, spend_target_completed=fuel_spend_paise>=300000,
    litres_target_completed=fuel_quantity_ml>=30000,
    mission_completed=verified_partner_refills>=2 and fuel_spend_paise>=300000 and fuel_quantity_ml>=30000,
    stamp_awarded=verified_partner_refills>=2 and fuel_spend_paise>=300000 and fuel_quantity_ml>=30000, updated_at=now()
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


create or replace function app_private.process_fuel(p_id uuid) returns text language plpgsql security definer set search_path='' as $$
declare f public.fuel_transactions%rowtype; v public.vehicles%rowtype; s public.stations%rowtype;
  price bigint; reason text; earned bigint; y integer; m integer; dev boolean; membership_stamps integer; multiplier integer;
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
  if f.payment_id is not null and not exists(select 1 from public.payments p where p.id=f.payment_id and p.user_id=f.user_id and p.vehicle_id=f.vehicle_id and p.station_id=f.station_id and p.amount_paise=f.amount_paise and p.status='succeeded') then reason:=coalesce(reason,'INVALID_PAYMENT'); end if;
  if f.points_earned<>0 or f.verified_at is not null or f.reward_contribution is not null or f.verification_method is not null then reason:=coalesce(reason,'INVALID_TRANSACTION'); end if;
  if reason is not null then
    update public.fuel_transactions set status='rejected',points_earned=0,rejection_code=reason,processed_at=now() where id=p_id;
    return 'rejected';
  end if;
  select development_verification_enabled into dev from app_private.settings where singleton;
  if not dev then return 'deferred'; end if; -- Production evidence verifier is intentionally not implemented.
  perform 1 from public.reward_accounts where user_id=f.user_id for update;
  if not found or exists(select 1 from public.reward_ledger where transaction_id=p_id and type='fuelEarn') then raise exception 'RECONCILIATION_REQUIRED'; end if;
  -- The tier before this transaction earns its stamp is used. Annual reset
  -- comes from this year's authoritative passport, not a stale account label.
  select total_stamps into membership_stamps from public.fuel_passports
    where user_id=f.user_id and year=extract(year from now() at time zone 'Asia/Kolkata');
  multiplier:=app_private.tier_multiplier(app_private.tier_for(coalesce(membership_stamps,0)));
  earned:=app_private.points_for_spend(f.amount_paise,multiplier);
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
    verification_method='development_structural',processor_version=2,
    reward_contribution=jsonb_build_object('user_id',f.user_id,'amount_paise',f.amount_paise,'quantity_ml',f.quantity_ml,'points',earned,'multiplier_basis_points',multiplier,'policy_version',2,'year',y,'month',m)
    where id=p_id;
  return 'verified';
end $$;

create or replace function public.reverse_fuel_transaction(p_transaction_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare operator_id text:=app_private.require_uid(); f public.fuel_transactions%rowtype; a public.reward_accounts%rowtype;
  c jsonb; y integer; m integer; earned bigint; begin
  if coalesce((auth.jwt()->'app_metadata'->>'fuelVerifier')::boolean,false) is not true then raise exception 'FORBIDDEN' using errcode='42501'; end if;
  select * into f from public.fuel_transactions where id=p_transaction_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if f.status='reversed' then return jsonb_build_object('result','already_reversed'); end if;
  if f.status<>'verified' or f.processor_version not in (1,2) or f.processor_version is null then raise exception 'INVALID_STATE'; end if;
  c:=f.reward_contribution; y:=(c->>'year')::integer; m:=(c->>'month')::integer; earned:=(c->>'points')::bigint;
  if c is null or c->>'user_id' is distinct from f.user_id or (c->>'amount_paise')::bigint is distinct from f.amount_paise
    or (c->>'quantity_ml')::bigint is distinct from f.quantity_ml or earned is distinct from f.points_earned
    or earned is distinct from app_private.points_for_spend(f.amount_paise,case when f.processor_version=1 then 10000 else (c->>'multiplier_basis_points')::integer end)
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



revoke all on all functions in schema app_private from public,anon,authenticated;
revoke all on function app_private.tier_multiplier(text),app_private.points_for_spend(bigint,integer) from public,anon,authenticated;
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    alter publication supabase_realtime add table public.payments;
  end if;
end $$;
