-- Razorpay sandbox receipts are deliberately outside real fuel/points tables.
create table public.razorpay_test_payments (
  id uuid primary key,
  user_id text not null references public.profiles(user_id),
  amount_paise bigint not null check(amount_paise between 100 and 10000),
  method text not null check(method in ('upi','card','other')),
  status text not null default 'creating'
    check(status in ('creating','created','authorized','captured','cancelled','refunded')),
  order_id text unique check(order_id ~ '^order_[A-Za-z0-9]+$'),
  payment_id text unique check(payment_id ~ '^pay_[A-Za-z0-9]+$'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index razorpay_one_open_test_order on public.razorpay_test_payments(user_id)
  where status in ('creating','created','authorized');
alter table public.razorpay_test_payments enable row level security;
revoke all on public.razorpay_test_payments from public,anon,authenticated;
grant select on public.razorpay_test_payments to authenticated;
grant select,insert,update on public.razorpay_test_payments to service_role;
create policy own_razorpay_test_receipts on public.razorpay_test_payments
  for select to authenticated using(user_id=(select public.current_user_id()));

create function public.reserve_razorpay_test_payment(p_user_id text,p_id uuid,
  p_amount_paise bigint,p_method text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare r razorpay_test_payments;
begin
  perform pg_advisory_xact_lock(hashtextextended('razorpay-test:'||p_user_id,0));
  select * into r from razorpay_test_payments where id=p_id;
  if found then
    if r.user_id<>p_user_id or r.amount_paise<>p_amount_paise or r.method<>p_method then
      raise exception 'Payment request conflict' using errcode='22023';
    end if;
    return jsonb_build_object('payment',to_jsonb(r),'create',false);
  end if;
  select * into r from razorpay_test_payments where user_id=p_user_id
    and status in ('creating','created','authorized');
  if found then return jsonb_build_object('payment',to_jsonb(r),'create',false); end if;
  insert into razorpay_test_payments(id,user_id,amount_paise,method)
    values(p_id,p_user_id,p_amount_paise,p_method) returning * into r;
  return jsonb_build_object('payment',to_jsonb(r),'create',true);
end $$;

create function public.attach_razorpay_test_order(p_id uuid,p_order_id text)
returns public.razorpay_test_payments language plpgsql security definer set search_path=public,pg_temp as $$
declare r razorpay_test_payments;
begin
  select * into strict r from razorpay_test_payments where id=p_id for update;
  if r.order_id is not null and r.order_id<>p_order_id then
    raise exception 'Order mismatch' using errcode='22023';
  end if;
  update razorpay_test_payments set order_id=p_order_id,
    status=case when status='creating' then 'created' else status end,updated_at=now()
    where id=p_id returning * into r;
  return r;
end $$;

create function public.apply_razorpay_test_payment(p_id uuid,p_order_id text,
  p_payment_id text,p_amount_paise bigint,p_status text)
returns public.razorpay_test_payments language plpgsql security definer set search_path=public,pg_temp as $$
declare r razorpay_test_payments;
begin
  select * into strict r from razorpay_test_payments where id=p_id for update;
  if r.order_id is distinct from p_order_id or r.amount_paise<>p_amount_paise
    or p_status not in ('authorized','captured','cancelled','refunded')
    or (r.payment_id is not null and p_payment_id is distinct from r.payment_id
        and r.status in ('captured','refunded'))
    or (p_status in ('authorized','captured','refunded') and p_payment_id is null) then
    raise exception 'Unmatched payment' using errcode='22023';
  end if;
  -- Late cancellation/authorization cannot downgrade capture; refund is final.
  if r.status='refunded' or (r.status='captured' and p_status<>'refunded') then return r; end if;
  update razorpay_test_payments set status=p_status,
    payment_id=coalesce(p_payment_id,payment_id),updated_at=now() where id=p_id returning * into r;
  return r;
end $$;
revoke all on function public.reserve_razorpay_test_payment(text,uuid,bigint,text) from public,anon,authenticated;
revoke all on function public.attach_razorpay_test_order(uuid,text) from public,anon,authenticated;
revoke all on function public.apply_razorpay_test_payment(uuid,text,text,bigint,text) from public,anon,authenticated;
grant execute on function public.reserve_razorpay_test_payment(text,uuid,bigint,text) to service_role;
grant execute on function public.attach_razorpay_test_order(uuid,text) to service_role;
grant execute on function public.apply_razorpay_test_payment(uuid,text,text,bigint,text) to service_role;
