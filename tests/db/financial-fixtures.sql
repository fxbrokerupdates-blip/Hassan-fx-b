-- Disposable historical fixtures, not market observations or provider responses.
insert into public.cot_currency_positions(currency,period,open_interest,asset_long,asset_short,leveraged_long,leveraged_short)
 select c, date '2001-01-01'+d, 1000, 200+d*10,100,300,200+d*10
 from unnest(array['AUD','CAD','CHF','EUR','GBP','JPY','NZD']) c cross join generate_series(0,1)d;
insert into public.macro_observations(provider,area,indicator,period,value) values
 ('BIS','US','policy_rate','2001-01-01',2.5),('BIS','US','policy_rate','2001-02-01',3.25),
 ('ECB','XM','deposit_rate','2001-02-01',1.5),('World Bank','US','gdp_growth','2000-01-01',2.75);

-- Historical chart fixture is isolated; separate from the desktop test's six-day 2001 fixture.
insert into public.fx_reference_rates(currency,period,units_per_eur)
select c,date '2000-01-01'+d,base*(1+d::numeric/1000) from (values ('AUD',1.5),('CAD',1.4),('CHF',0.9),('GBP',0.8),('JPY',150.0),('NZD',1.6),('USD',1.1)) s(c,base) cross join generate_series(0,5)d;
