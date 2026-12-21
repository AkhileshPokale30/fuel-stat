-- Optional, explicit link between a business-maintained station and a Mappls POI.
-- The client cannot create partners or update this link under the existing RLS.
alter table public.stations add column if not exists mappls_pin text
  check (mappls_pin is null or mappls_pin ~ '^[A-Za-z0-9]{6}$');
create unique index if not exists stations_mappls_pin_unique
  on public.stations (upper(mappls_pin)) where mappls_pin is not null;
