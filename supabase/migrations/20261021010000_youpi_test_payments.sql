-- Experimental personal-account payments are deliberately separate from fuel
-- settlement. Their IDs cannot satisfy fuel_transactions.payment_id's FK.
create table public.youpi_test_payments (
  id uuid primary key,
  user_id text not null references public.profiles(user_id),
  vehicle_id uuid not null,
  station_id uuid not null references public.stations(id),
  amount_paise bigint not null check(amount_paise between 100 and 10000),
  status text not null default 'created' check(status in ('created','processing','succeeded','failed')),
  provider_reference uuid unique,
  checkout_url text check(length(checkout_url)<=2048),
  utr text check(utr ~ '^[0-9]{12}$'),
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  foreign key(vehicle_id,user_id) references public.vehicles(id,user_id)
);
create unique index youpi_one_pending_per_user on public.youpi_test_payments(user_id)
  where status in ('created','processing');
create unique index youpi_unique_utr on public.youpi_test_payments(utr) where utr is not null;
alter table public.youpi_test_payments enable row level security;
revoke all on public.youpi_test_payments from public,anon,authenticated;
grant select on public.youpi_test_payments to authenticated;
grant select,insert,update on public.youpi_test_payments to service_role;
create policy own_youpi_test_read on public.youpi_test_payments for select to authenticated
  using(user_id=(select public.current_user_id()));

-- Called only by the authenticated Edge Function after validating the JWT.
create function public.reserve_youpi_test_payment(p_user_id text,p_id uuid,
  p_vehicle_id uuid,p_station_id uuid,p_amount_paise bigint)
returns public.youpi_test_payments language plpgsql security definer set search_path=public,pg_temp as $$
declare existing public.youpi_test_payments;
begin
  perform pg_advisory_xact_lock(hashtextextended('youpi:'||p_user_id,0));
  select * into existing from youpi_test_payments where id=p_id;
  if found then
    if existing.user_id<>p_user_id or existing.vehicle_id<>p_vehicle_id
      or existing.station_id<>p_station_id or existing.amount_paise<>p_amount_paise then
      raise exception 'Payment request conflict' using errcode='22023';
    end if;
    return existing;
  end if;
  -- Recover the same pending order after network failures or app restarts.
  select * into existing from youpi_test_payments
    where user_id=p_user_id and status in ('created','processing');
  if found then return existing; end if;
  if not exists(select 1 from vehicles where id=p_vehicle_id and user_id=p_user_id)
    or not exists(select 1 from stations where id=p_station_id and active and is_partner) then
    raise exception 'Invalid vehicle or partner station' using errcode='22023';
  end if;
  insert into youpi_test_payments(id,user_id,vehicle_id,station_id,amount_paise)
    values(p_id,p_user_id,p_vehicle_id,p_station_id,p_amount_paise) returning * into existing;
  return existing;
end $$;
revoke all on function public.reserve_youpi_test_payment(text,uuid,uuid,uuid,bigint) from public,anon,authenticated;
grant execute on function public.reserve_youpi_test_payment(text,uuid,uuid,uuid,bigint) to service_role;

-- A retry cannot downgrade success or substitute another session/amount/UTR.
create function public.apply_youpi_test_event(p_id uuid,p_reference uuid,
  p_amount_paise bigint,p_event text,p_utr text)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare payment public.youpi_test_payments;
begin
  select * into payment from youpi_test_payments where id=p_id for update;
  if not found or payment.provider_reference is distinct from p_reference
    or payment.amount_paise<>p_amount_paise then
    raise exception 'Unmatched payment event' using errcode='22023';
  end if;
  if p_event not in ('SUCCESS','FAILED','EXPIRED','CANCELLED') then
    raise exception 'Invalid event' using errcode='22023';
  end if;
  if p_event='SUCCESS' and (p_utr is null or p_utr !~ '^[0-9]{12}$') then
    raise exception 'Invalid reference' using errcode='22023';
  end if;
  if payment.status='succeeded' then
    if p_event='SUCCESS' and payment.utr is distinct from p_utr then
      raise exception 'Conflicting payment reference' using errcode='22023';
    end if;
    return;
  end if;
  update youpi_test_payments set
    status=case when p_event='SUCCESS' then 'succeeded' else 'failed' end,
    utr=case when p_event='SUCCESS' then p_utr else null end,completed_at=now()
    where id=p_id;
end $$;
revoke all on function public.apply_youpi_test_event(uuid,uuid,bigint,text,text) from public,anon,authenticated;
grant execute on function public.apply_youpi_test_event(uuid,uuid,bigint,text,text) to service_role;
