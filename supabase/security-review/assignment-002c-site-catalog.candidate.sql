-- Review-only reconciliation of the approved static navigation/footer catalog.
-- Preserve legacy rows unchanged; marker activates the existing managed tables.
begin;
do $guard$
begin
 if exists(select 1 from public.website_settings where key='site.catalog_version') or exists(select 1 from public.navigation_items where id::text like 'f2002c00-0000-4000-8000-%') or exists(select 1 from public.footer_sections where starts_with(column_key,'premium_catalog_')) then
 raise exception 'Catalog already exists; refuse to overwrite administrative edits';
 end if;
end $guard$;
insert into public.navigation_items(id,parent_id,label,href,sort_order,is_visible) values
('f2002c00-0000-4000-8000-000000000001',null,'Home','/',10,true),
('f2002c00-0000-4000-8000-000000000002',null,'Brokers','/brokers',20,true),
('f2002c00-0000-4000-8000-000000000003',null,'News','/news',30,true),
('f2002c00-0000-4000-8000-000000000004',null,'Markets','/markets',40,true),
('f2002c00-0000-4000-8000-000000000005',null,'Economic Calendar','/economic-calendar',50,true),
('f2002c00-0000-4000-8000-000000000006',null,'Data','/economic-data',60,true),
('f2002c00-0000-4000-8000-000000000007',null,'Trading Tools','/trading-tools',70,true);
insert into public.navigation_items(id,parent_id,label,href,sort_order,is_visible) values
('f2002c00-0000-4000-8000-000000000101','f2002c00-0000-4000-8000-000000000002','All Brokers','/brokers',10,true),
('f2002c00-0000-4000-8000-000000000102','f2002c00-0000-4000-8000-000000000002','Broker Comparison','/brokers/compare',20,true),
('f2002c00-0000-4000-8000-000000000103','f2002c00-0000-4000-8000-000000000002','Broker Reviews','/brokers?rated=1',30,true),
('f2002c00-0000-4000-8000-000000000104','f2002c00-0000-4000-8000-000000000002','Broker Regulation','/broker-safety',40,true),
('f2002c00-0000-4000-8000-000000000105','f2002c00-0000-4000-8000-000000000002','Broker Promotions','/category/promotions-bonuses',50,true),
('f2002c00-0000-4000-8000-000000000106','f2002c00-0000-4000-8000-000000000002','IB & Partnerships','/partnerships',60,true),
('f2002c00-0000-4000-8000-000000000107','f2002c00-0000-4000-8000-000000000003','Latest News','/news',10,true),
('f2002c00-0000-4000-8000-000000000108','f2002c00-0000-4000-8000-000000000003','Forex News','/news?market=forex',20,true),
('f2002c00-0000-4000-8000-000000000109','f2002c00-0000-4000-8000-000000000003','Gold News','/news?market=gold',30,true),
('f2002c00-0000-4000-8000-000000000110','f2002c00-0000-4000-8000-000000000003','Broker News','/broker-updates',40,true),
('f2002c00-0000-4000-8000-000000000111','f2002c00-0000-4000-8000-000000000003','Market Analysis','/news?market=market_analysis',50,true),
('f2002c00-0000-4000-8000-000000000112','f2002c00-0000-4000-8000-000000000003','Trading Updates','/trading-updates',60,true),
('f2002c00-0000-4000-8000-000000000113','f2002c00-0000-4000-8000-000000000004','Market Overview','/markets',10,true),
('f2002c00-0000-4000-8000-000000000114','f2002c00-0000-4000-8000-000000000004','Forex · EUR/USD','/markets/eurusd',20,true),
('f2002c00-0000-4000-8000-000000000115','f2002c00-0000-4000-8000-000000000004','Commodities · Gold','/markets/xauusd',30,true),
('f2002c00-0000-4000-8000-000000000116','f2002c00-0000-4000-8000-000000000004','Indices · US Dollar Index','/markets/dxy',40,true),
('f2002c00-0000-4000-8000-000000000117','f2002c00-0000-4000-8000-000000000004','Cryptocurrencies · Bitcoin','/markets/btcusd',50,true),
('f2002c00-0000-4000-8000-000000000118','f2002c00-0000-4000-8000-000000000004','Forex Heatmap','/forex-heatmap',60,true),
('f2002c00-0000-4000-8000-000000000119','f2002c00-0000-4000-8000-000000000006','Economic Data','/economic-data',10,true),
('f2002c00-0000-4000-8000-000000000120','f2002c00-0000-4000-8000-000000000006','Central Banks','/central-banks',20,true),
('f2002c00-0000-4000-8000-000000000121','f2002c00-0000-4000-8000-000000000006','COT Reports','/cot-reports',30,true),
('f2002c00-0000-4000-8000-000000000122','f2002c00-0000-4000-8000-000000000006','Market Intelligence','/market-intelligence',40,true),
('f2002c00-0000-4000-8000-000000000123','f2002c00-0000-4000-8000-000000000006','Currency Strength','/currency-strength',50,true),
('f2002c00-0000-4000-8000-000000000124','f2002c00-0000-4000-8000-000000000006','Currency Correlation','/currency-correlation',60,true),
('f2002c00-0000-4000-8000-000000000125','f2002c00-0000-4000-8000-000000000006','Market Volatility','/market-volatility',70,true),
('f2002c00-0000-4000-8000-000000000126','f2002c00-0000-4000-8000-000000000007','All Trading Tools','/trading-tools',10,true),
('f2002c00-0000-4000-8000-000000000127','f2002c00-0000-4000-8000-000000000007','Pip Calculator','/trading-tools/pip',20,true),
('f2002c00-0000-4000-8000-000000000128','f2002c00-0000-4000-8000-000000000007','Position Size Calculator','/trading-tools/position-size',30,true),
('f2002c00-0000-4000-8000-000000000129','f2002c00-0000-4000-8000-000000000007','Profit Calculator','/trading-tools/profit',40,true),
('f2002c00-0000-4000-8000-000000000130','f2002c00-0000-4000-8000-000000000007','Margin Calculator','/trading-tools/margin',50,true),
('f2002c00-0000-4000-8000-000000000131','f2002c00-0000-4000-8000-000000000007','Currency Converter','/trading-tools/currency-converter',60,true),
('f2002c00-0000-4000-8000-000000000132','f2002c00-0000-4000-8000-000000000007','Risk / Reward Calculator','/trading-tools/risk-reward',70,true),
('f2002c00-0000-4000-8000-000000000133','f2002c00-0000-4000-8000-000000000007','Trading Sessions','/trading-sessions',80,true);
insert into public.footer_sections(column_key,title,items,sort_order,is_visible) values
('premium_catalog_broker_research','Broker Research','[{"href":"/brokers","label":"All Brokers"},{"href":"/brokers/compare","label":"Compare Brokers"},{"href":"/broker-safety","label":"Broker Regulation"},{"href":"/category/promotions-bonuses","label":"Broker Promotions"}]'::jsonb,10,true),
('premium_catalog_markets_news','Markets & News','[{"href":"/markets","label":"Markets"},{"href":"/economic-calendar","label":"Economic Calendar"},{"href":"/news","label":"Latest News"},{"href":"/economic-data","label":"Economic Data"}]'::jsonb,20,true),
('premium_catalog_trading_resources','Trading Resources','[{"href":"/trading-tools","label":"Trading Tools"},{"href":"/trading-sessions","label":"Trading Sessions"},{"href":"/free-tools","label":"Free Resources"},{"href":"/partnerships","label":"IB & Partnerships"}]'::jsonb,30,true),
('premium_catalog_company','Company','[{"href":"/about","label":"About Us"},{"href":"/contact","label":"Contact Us"},{"href":"/privacy","label":"Privacy Policy"},{"href":"/terms","label":"Terms & Conditions"},{"href":"/disclaimer","label":"Risk Disclosure"}]'::jsonb,40,true);
-- Preserve the approved footer's existing nonduplicate legacy extras.
insert into public.footer_sections(column_key,title,items,sort_order,is_visible)
select 'premium_catalog_legacy_'||c.column_key,c.title,x.items,1000+c.sort_order,true
from public.footer_sections c
cross join lateral (select jsonb_agg(i.value order by i.ord) items from jsonb_array_elements(case when jsonb_typeof(c.items)='array' then c.items else '[]'::jsonb end) with ordinality i(value,ord)
where i.value->>'href' is not null and i.value->>'href' not in ('/brokers','/brokers/compare','/broker-safety','/category/promotions-bonuses','/markets','/economic-calendar','/news','/economic-data','/trading-tools','/trading-sessions','/free-tools','/partnerships','/about','/contact','/privacy','/terms','/disclaimer')) x
where c.is_visible and not starts_with(c.column_key,'premium_catalog_') and x.items is not null;
insert into public.website_settings(key,value,is_public,description) values ('site.catalog_version','{"version":1}',true,'Approved premium navigation/footer catalog activation');
commit;
