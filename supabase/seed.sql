-- LOCAL DEVELOPMENT ONLY. Fictional fixtures, not real commercial partners.
-- Does NOT enable structural approval or seed user balances/passports.
insert into public.stations(id,name,brand,address,latitude,longitude,is_partner,petrol_price_paise,diesel_price_paise,development_seed) values
('10000000-0000-4000-8000-000000000001','DEVELOPMENT DEMO · North pump','Fictional','Demo area North',12.9716,77.5946,true,10000,9000,true),
('10000000-0000-4000-8000-000000000002','DEVELOPMENT DEMO · East pump','Fictional','Demo area East',12.98,77.61,true,10200,9200,true),
('10000000-0000-4000-8000-000000000003','DEVELOPMENT DEMO · South pump','Fictional','Demo area South',12.95,77.59,true,10100,9100,true),
('10000000-0000-4000-8000-000000000004','DEVELOPMENT DEMO · Nonpartner pump','Fictional','Demo area West',12.97,77.56,false,10000,9000,true)
on conflict(id) do nothing;
insert into public.rewards(id,title,description,points_cost,type,value_paise,development_seed) values
('20000000-0000-4000-8000-000000000001','DEVELOPMENT DEMO · Fuel request','Fictional; fulfilment not implemented',75,'fuelVoucher',5000,true),
('20000000-0000-4000-8000-000000000002','DEVELOPMENT DEMO · Wash request','Fictional; fulfilment not implemented',150,'carWash',null,true),
('20000000-0000-4000-8000-000000000003','DEVELOPMENT DEMO · Service request','Fictional; fulfilment not implemented',300,'serviceVoucher',null,true)
on conflict(id) do nothing;
