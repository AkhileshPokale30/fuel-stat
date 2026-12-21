-- Firebase subjects are TEXT, never references to auth.users/UUID auth.uid().
create schema if not exists app_private;
revoke all on schema app_private from public, anon, authenticated;
create table app_private.settings (
  singleton boolean primary key default true check (singleton),
  firebase_project_id text not null default 'fule-stat',
  development_verification_enabled boolean not null default false
);
insert into app_private.settings(singleton) values (true);
revoke all on app_private.settings from public, anon, authenticated;

create table public.profiles (
  user_id text primary key check (length(user_id) between 1 and 128),
  display_name text not null default '' check(length(display_name)<=100),
  email text not null default '' check(length(email)<=320),
  photo_url text check(length(photo_url)<=2048), phone_number text check(length(phone_number)<=32),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.vehicles (
  id uuid primary key default gen_random_uuid(), user_id text not null references public.profiles(user_id),
  nickname text not null check(length(nickname) between 1 and 100),
  registration_number text not null check(length(registration_number) between 1 and 32),
  vehicle_type text not null check(length(vehicle_type) between 1 and 32),
  fuel_type text not null check(fuel_type in ('petrol','diesel')),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique(id,user_id)
);
create index vehicles_user_id_idx on public.vehicles(user_id);
create table public.stations (
  id uuid primary key default gen_random_uuid(), name text not null, brand text not null default '', address text not null default '',
  latitude double precision not null default 0 check(latitude between -90 and 90),
  longitude double precision not null default 0 check(longitude between -180 and 180),
  is_partner boolean not null default false, petrol_price_paise bigint, diesel_price_paise bigint,
  supported_fuel_types text[] check(supported_fuel_types <@ array['petrol','diesel']::text[]),
  active boolean not null default true, development_seed boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check(petrol_price_paise is null or petrol_price_paise between 1 and 100000),
  check(diesel_price_paise is null or diesel_price_paise between 1 and 100000)
);
create table public.reward_accounts (
  user_id text primary key references public.profiles(user_id),
  available_points bigint not null default 0 check(available_points>=0),
  lifetime_points bigint not null default 0 check(lifetime_points>=0),
  current_tier text not null default 'bronze' check(current_tier in ('bronze','silver','gold','platinum')),
  stamps_completed integer not null default 0 check(stamps_completed between 0 and 12),
  tier_year integer, updated_at timestamptz not null default now()
);
create table public.fuel_transactions (
  id uuid primary key default gen_random_uuid(), user_id text not null references public.profiles(user_id),
  vehicle_id uuid not null references public.vehicles(id) on delete restrict,
  station_id uuid not null references public.stations(id) on delete restrict,
  fuel_type text not null check(fuel_type in ('petrol','diesel')),
  amount_paise bigint not null check(amount_paise between 10000 and 1000000),
  quantity_ml bigint not null check(quantity_ml between 1 and 200000),
  price_per_litre_paise bigint not null check(price_per_litre_paise between 1 and 100000),
  status text not null default 'pending' check(status in ('pending','verified','rejected','reversed')),
  points_earned bigint not null default 0 check(points_earned>=0),
  created_at timestamptz not null default now(), verified_at timestamptz,
  processed_at timestamptz, reversed_at timestamptz, rejection_code text,
  verification_method text, processor_version integer, reward_contribution jsonb
);
create index fuel_transactions_user_created_idx on public.fuel_transactions(user_id,created_at desc);
create index fuel_transactions_station_idx on public.fuel_transactions(station_id);
create index fuel_transactions_vehicle_idx on public.fuel_transactions(vehicle_id);
create table public.monthly_progress (
  user_id text not null references public.profiles(user_id), year integer not null check(year between 1970 and 9999),
  month integer not null check(month between 1 and 12),
  fuel_spend_paise bigint not null default 0 check(fuel_spend_paise>=0),
  fuel_quantity_ml bigint not null default 0 check(fuel_quantity_ml>=0),
  verified_refills integer not null default 0 check(verified_refills>=0),
  verified_partner_refills integer not null default 0 check(verified_partner_refills>=0),
  first_refill_completed boolean not null default false, second_refill_completed boolean not null default false,
  verified_refill_completed boolean not null default false, litres_target_completed boolean not null default false,
  mission_completed boolean not null default false, stamp_awarded boolean not null default false,
  updated_at timestamptz not null default now(), primary key(user_id,year,month),
  check(verified_partner_refills<=verified_refills)
);
create table public.fuel_passports (
  user_id text not null references public.profiles(user_id), year integer not null check(year between 1970 and 9999),
  completed_months integer[] not null default '{}', total_stamps integer not null default 0 check(total_stamps between 0 and 12),
  annual_reward_unlocked boolean not null default false, updated_at timestamptz not null default now(),
  primary key(user_id,year), check(completed_months <@ array[1,2,3,4,5,6,7,8,9,10,11,12])
);
create table public.rewards (
  id uuid primary key default gen_random_uuid(), title text not null, description text not null default '',
  points_cost bigint not null check(points_cost>0), type text not null, value_paise bigint check(value_paise>=0),
  active boolean not null default true, development_seed boolean not null default false, created_at timestamptz not null default now()
);
create table public.redemptions (
  id uuid primary key default gen_random_uuid(), user_id text not null references public.profiles(user_id),
  reward_id uuid not null references public.rewards(id), points_spent bigint not null check(points_spent>0),
  status text not null default 'pending' check(status in ('pending','fulfilled','rejected','cancelled')),
  request_id text not null check(request_id ~ '^[A-Za-z0-9_-]{16,128}$'),
  created_at timestamptz not null default now(), redeemed_at timestamptz, unique(user_id,request_id)
);
create index redemptions_user_created_idx on public.redemptions(user_id,created_at desc);
create table public.reward_ledger (
  id uuid primary key default gen_random_uuid(), user_id text not null references public.profiles(user_id),
  transaction_id uuid references public.fuel_transactions(id), redemption_id uuid references public.redemptions(id),
  type text not null check(type in ('fuelEarn','rewardRedeem','reversal','manualAdjustment','referral','bonus')),
  points bigint not null, reason text not null, created_at timestamptz not null default now(),
  check((type='fuelEarn' and transaction_id is not null and redemption_id is null and points>0) or
    (type='reversal' and transaction_id is not null and redemption_id is null and points<0) or
    (type='rewardRedeem' and redemption_id is not null and transaction_id is null and points<0) or
    type in ('manualAdjustment','referral','bonus'))
);
create unique index ledger_one_fuel_earn on public.reward_ledger(transaction_id) where type='fuelEarn';
create unique index ledger_one_fuel_reversal on public.reward_ledger(transaction_id) where type='reversal';
create unique index ledger_one_redemption_debit on public.reward_ledger(redemption_id) where type='rewardRedeem';
create index reward_ledger_user_created_idx on public.reward_ledger(user_id,created_at desc);

create function app_private.set_updated_at() returns trigger language plpgsql set search_path='' as $$
begin new.updated_at=now(); return new; end $$;
create trigger profile_updated before update on public.profiles for each row execute function app_private.set_updated_at();
create trigger vehicle_updated before update on public.vehicles for each row execute function app_private.set_updated_at();
-- No user-triggered security-definer function is left executable by PUBLIC.
revoke all on all functions in schema app_private from public,anon,authenticated;
