-- SECURITY DEFINER helpers have a fixed search_path; project/subject guards also
-- protect self-hosting and RPC paths where table RLS is bypassed by the owner.
create function app_private.firebase_uid() returns text language sql stable security definer set search_path='' as $$
  select case when auth.jwt()->>'role'='authenticated'
    and auth.jwt()->>'iss'='https://securetoken.google.com/'||s.firebase_project_id
    and auth.jwt()->>'aud'=s.firebase_project_id
    and length(auth.jwt()->>'sub') between 1 and 128 then auth.jwt()->>'sub' end
  from app_private.settings s where singleton
$$;
create function public.current_firebase_uid() returns text language sql stable security definer set search_path='' as $$
  select app_private.firebase_uid()
$$;
revoke all on function public.current_firebase_uid() from public,anon;
grant execute on function public.current_firebase_uid() to authenticated;

do $$ declare t text; begin
  foreach t in array array['profiles','vehicles','stations','fuel_transactions','reward_accounts','reward_ledger','monthly_progress','fuel_passports','rewards','redemptions'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from public, anon, authenticated',t);
    execute format('grant select on public.%I to authenticated',t);
    execute format('create policy firebase_project_only on public.%I as restrictive to authenticated using ((select public.current_firebase_uid()) is not null) with check ((select public.current_firebase_uid()) is not null)',t);
  end loop;
end $$;
create policy own_profile_read on public.profiles for select to authenticated using(user_id=(select public.current_firebase_uid()));
create policy own_profile_insert on public.profiles for insert to authenticated with check(user_id=(select public.current_firebase_uid()) and email=coalesce(auth.jwt()->>'email',''));
create policy own_profile_update on public.profiles for update to authenticated using(user_id=(select public.current_firebase_uid())) with check(user_id=(select public.current_firebase_uid()));
grant insert(user_id,display_name,email,photo_url,phone_number),update(display_name,photo_url,phone_number) on public.profiles to authenticated;
create policy own_vehicle_read on public.vehicles for select to authenticated using(user_id=(select public.current_firebase_uid()));
create policy own_vehicle_insert on public.vehicles for insert to authenticated with check(user_id=(select public.current_firebase_uid()));
create policy own_vehicle_update on public.vehicles for update to authenticated using(user_id=(select public.current_firebase_uid())) with check(user_id=(select public.current_firebase_uid()));
create policy own_vehicle_delete on public.vehicles for delete to authenticated using(user_id=(select public.current_firebase_uid()));
grant insert(id,user_id,nickname,registration_number,vehicle_type,fuel_type),update(nickname,registration_number,vehicle_type,fuel_type),delete on public.vehicles to authenticated;
create policy active_station_read on public.stations for select to authenticated using(active);
create policy active_reward_read on public.rewards for select to authenticated using(active);
create policy own_fuel_read on public.fuel_transactions for select to authenticated using(user_id=(select public.current_firebase_uid()));
create policy own_pending_insert on public.fuel_transactions for insert to authenticated with check(
  user_id=(select public.current_firebase_uid()) and status='pending' and points_earned=0 and verified_at is null
  and verification_method is null and reward_contribution is null and processed_at is null
  and exists(select 1 from public.vehicles v where v.id=vehicle_id and v.user_id=(select public.current_firebase_uid()))
);
grant insert(id,user_id,vehicle_id,station_id,fuel_type,amount_paise,quantity_ml,price_per_litre_paise) on public.fuel_transactions to authenticated;
do $$ declare t text; begin
  foreach t in array array['reward_accounts','reward_ledger','monthly_progress','fuel_passports','redemptions'] loop
    execute format('create policy owner_read on public.%I for select to authenticated using(user_id=(select public.current_firebase_uid()))',t);
  end loop;
end $$;
revoke all on all functions in schema app_private from public,anon,authenticated;
