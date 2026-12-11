-- Synthetic six-date ECB-shaped reference fixture for isolated acceptance only.
insert into public.fx_reference_rates(currency,period,units_per_eur)
select c,date '2000-01-01'+d,base*(1+d::numeric/1000) from (values ('AUD',1.5),('CAD',1.4),('CHF',0.9),('GBP',0.8),('JPY',150.0),('NZD',1.6),('USD',1.1)) s(c,base) cross join generate_series(0,5)d;
