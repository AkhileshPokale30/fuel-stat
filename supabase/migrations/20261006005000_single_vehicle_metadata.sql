-- Additive vehicle-only upgrade. Existing identities, vehicles, transactions,
-- reward accounts, missions and stamps are preserved. Abort on duplicate owners
-- instead of deleting or merging any vehicle referenced by fuel history.
do $$ begin
  if exists(select 1 from public.vehicles group by user_id having count(*)>1) then
    raise exception 'Fuel Stat requires audited resolution of duplicate vehicles';
  end if;
end $$;

alter table public.vehicles add constraint vehicles_one_per_user unique(user_id);
alter table public.vehicles add column make text check(length(make)<=100),
  add column model text check(length(model)<=100),
  add column model_year integer check(model_year between 1886 and 2100);
grant insert(make,model,model_year),update(make,model,model_year) on public.vehicles to authenticated;

-- The existing owned read/write RLS and core column grants remain intact.
notify pgrst, 'reload schema';
