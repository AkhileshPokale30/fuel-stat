-- User-selected Firebase Auth project. Keep the already-deployed migrations
-- unchanged and refuse to reinterpret existing user IDs as another project.
do $$
declare previous_project text;
begin
  lock table public.profiles, public.vehicles, public.fuel_transactions,
    public.reward_accounts, public.reward_ledger, public.monthly_progress,
    public.fuel_passports, public.redemptions in share mode;

  select firebase_project_id into previous_project
    from app_private.settings where singleton for update;
  if not found then
    raise exception 'Firebase settings missing; operator review required';
  end if;

  if previous_project = 'fuel-stat-ba651' then
    return;
  end if;
  if previous_project <> 'fule-stat' then
    raise exception 'Unexpected Firebase project; operator review required';
  end if;

  if exists(select 1 from public.profiles)
    or exists(select 1 from public.vehicles)
    or exists(select 1 from public.fuel_transactions)
    or exists(select 1 from public.reward_accounts)
    or exists(select 1 from public.reward_ledger)
    or exists(select 1 from public.monthly_progress)
    or exists(select 1 from public.fuel_passports)
    or exists(select 1 from public.redemptions) then
    raise exception 'Existing user data requires an audited Firebase identity migration';
  end if;

  update app_private.settings set firebase_project_id = 'fuel-stat-ba651'
    where singleton;
  alter table app_private.settings alter column firebase_project_id
    set default 'fuel-stat-ba651';
end $$;
