-- Gate: apply only after verifying all expanded photo assets on the production domain.
begin;
create or replace function fx_news_evidence.assign_reference_photo()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $fn$
declare k text;t text:=coalesce(new.title,'');s text:=coalesce(new.source_name,'');
begin
 if new.status is distinct from 'published' or new.is_sample is distinct from false or nullif(btrim(new.featured_image_url),'') is not null then return new;end if;
 k:=coalesce(case
 when s ~* '\ySEC\y|Securities and Exchange Commission' then 'sec'
 when s ~* '\yFederal Reserve\y|\yFOMC\y|\yFed\y' then 'fed'
 when s ~* '\yBank of Canada\y' then 'boc'
 when s ~* '\yReserve Bank of Australia\y|\yRBA\y' then 'rba'
 when s ~* 'Financial Crimes Enforcement Network|\yFinCEN\y|US Department of the Treasury' then 'treasury'
 when s ~* '\yHM Treasury\y|\yUK Treasury\y' then 'hmt'
 when s ~* '\y(gold|xauusd|precious metals)\y' then 'gold'
 when s ~* 'Federal Energy Regulatory Commission|\y(gas pipeline|natural gas|compressor station)\y|energy regulator issues assessment' then 'gas'
 when s ~* 'fuel watchdog|retail fuel|petrol prices|fuel retail' then 'fuel'
 when s ~* '\y(oil|crude|wti|brent|petroleum)\y' then 'oil'
 when s ~* 'International Trade Administration|Trade Representative|Trade Remedies Authority|\y(tariffs?|international trade|trade review|shipping|exports?|imports?|antidumping|anti-dumping|countervailing|trade deficit|trade gap|trade agreement|trade committee|trade checks|maritime technology)\y' then 'trade'
 when s ~* '\y(consumer prices|consumer price index|CPI|inflation)\y' then 'retail'
 when s ~* '\y(payrolls?|employment|unemployment|jobs report|labour market|labor market)\y' then 'jobs'
 when s ~* '\y(farm stewardship|farm payments|agriculture|agricultural)\y' then 'farm'
 when s ~* '\y(production output|industrial production|manufacturing|manufacturers|ceramics)\y' then 'factory'
 when s ~* '\yUK\y.*\y(GDP|gross domestic product|services output|economic growth)\y' then 'london'
 when s ~* '\y(NYSE|New York Stock Exchange|US equities|US stocks|Wall Street)\y' then 'nyse'
 else null end,case
 when t ~* '\ySEC\y|Securities and Exchange Commission' then 'sec'
 when t ~* '\yFederal Reserve\y|\yFOMC\y|\yFed\y' then 'fed'
 when t ~* '\yBank of Canada\y' then 'boc'
 when t ~* '\yReserve Bank of Australia\y|\yRBA\y' then 'rba'
 when t ~* 'Financial Crimes Enforcement Network|\yFinCEN\y|US Department of the Treasury' then 'treasury'
 when t ~* '\yHM Treasury\y|\yUK Treasury\y' then 'hmt'
 when t ~* '\y(gold|xauusd|precious metals)\y' then 'gold'
 when t ~* 'Federal Energy Regulatory Commission|\y(gas pipeline|natural gas|compressor station)\y|energy regulator issues assessment' then 'gas'
 when t ~* 'fuel watchdog|retail fuel|petrol prices|fuel retail' then 'fuel'
 when t ~* '\y(oil|crude|wti|brent|petroleum)\y' then 'oil'
 when t ~* 'International Trade Administration|Trade Representative|Trade Remedies Authority|\y(tariffs?|international trade|trade review|shipping|exports?|imports?|antidumping|anti-dumping|countervailing|trade deficit|trade gap|trade agreement|trade committee|trade checks|maritime technology)\y' then 'trade'
 when t ~* '\y(consumer prices|consumer price index|CPI|inflation)\y' then 'retail'
 when t ~* '\y(payrolls?|employment|unemployment|jobs report|labour market|labor market)\y' then 'jobs'
 when t ~* '\y(farm stewardship|farm payments|agriculture|agricultural)\y' then 'farm'
 when t ~* '\y(production output|industrial production|manufacturing|manufacturers|ceramics)\y' then 'factory'
 when t ~* '\yUK\y.*\y(GDP|gross domestic product|services output|economic growth)\y' then 'london'
 when t ~* '\y(NYSE|New York Stock Exchange|US equities|US stocks|Wall Street)\y' then 'nyse'
 else null end);
 if k is not null then new.featured_image_url:='https://www.forexbrokerupdates.com/pages/images/editorial/'||k||'-960.webp';end if;
 return new;
end $fn$;
revoke all on function fx_news_evidence.assign_reference_photo() from public,anon,authenticated,service_role;
update public.news_articles set featured_image_url=null where status='published' and not is_sample and nullif(btrim(featured_image_url),'') is null and (coalesce(source_name,'') ~* '\ySEC\y|Securities and Exchange Commission' or coalesce(title,'') ~* '\ySEC\y|Securities and Exchange Commission'
 or coalesce(source_name,'') ~* '\yFederal Reserve\y|\yFOMC\y|\yFed\y' or coalesce(title,'') ~* '\yFederal Reserve\y|\yFOMC\y|\yFed\y'
 or coalesce(source_name,'') ~* '\yBank of Canada\y' or coalesce(title,'') ~* '\yBank of Canada\y'
 or coalesce(source_name,'') ~* '\yReserve Bank of Australia\y|\yRBA\y' or coalesce(title,'') ~* '\yReserve Bank of Australia\y|\yRBA\y'
 or coalesce(source_name,'') ~* 'Financial Crimes Enforcement Network|\yFinCEN\y|US Department of the Treasury' or coalesce(title,'') ~* 'Financial Crimes Enforcement Network|\yFinCEN\y|US Department of the Treasury'
 or coalesce(source_name,'') ~* '\yHM Treasury\y|\yUK Treasury\y' or coalesce(title,'') ~* '\yHM Treasury\y|\yUK Treasury\y'
 or coalesce(source_name,'') ~* '\y(gold|xauusd|precious metals)\y' or coalesce(title,'') ~* '\y(gold|xauusd|precious metals)\y'
 or coalesce(source_name,'') ~* 'Federal Energy Regulatory Commission|\y(gas pipeline|natural gas|compressor station)\y|energy regulator issues assessment' or coalesce(title,'') ~* 'Federal Energy Regulatory Commission|\y(gas pipeline|natural gas|compressor station)\y|energy regulator issues assessment'
 or coalesce(source_name,'') ~* 'fuel watchdog|retail fuel|petrol prices|fuel retail' or coalesce(title,'') ~* 'fuel watchdog|retail fuel|petrol prices|fuel retail'
 or coalesce(source_name,'') ~* '\y(oil|crude|wti|brent|petroleum)\y' or coalesce(title,'') ~* '\y(oil|crude|wti|brent|petroleum)\y'
 or coalesce(source_name,'') ~* 'International Trade Administration|Trade Representative|Trade Remedies Authority|\y(tariffs?|international trade|trade review|shipping|exports?|imports?|antidumping|anti-dumping|countervailing|trade deficit|trade gap|trade agreement|trade committee|trade checks|maritime technology)\y' or coalesce(title,'') ~* 'International Trade Administration|Trade Representative|Trade Remedies Authority|\y(tariffs?|international trade|trade review|shipping|exports?|imports?|antidumping|anti-dumping|countervailing|trade deficit|trade gap|trade agreement|trade committee|trade checks|maritime technology)\y'
 or coalesce(source_name,'') ~* '\y(consumer prices|consumer price index|CPI|inflation)\y' or coalesce(title,'') ~* '\y(consumer prices|consumer price index|CPI|inflation)\y'
 or coalesce(source_name,'') ~* '\y(payrolls?|employment|unemployment|jobs report|labour market|labor market)\y' or coalesce(title,'') ~* '\y(payrolls?|employment|unemployment|jobs report|labour market|labor market)\y'
 or coalesce(source_name,'') ~* '\y(farm stewardship|farm payments|agriculture|agricultural)\y' or coalesce(title,'') ~* '\y(farm stewardship|farm payments|agriculture|agricultural)\y'
 or coalesce(source_name,'') ~* '\y(production output|industrial production|manufacturing|manufacturers|ceramics)\y' or coalesce(title,'') ~* '\y(production output|industrial production|manufacturing|manufacturers|ceramics)\y'
 or coalesce(source_name,'') ~* '\yUK\y.*\y(GDP|gross domestic product|services output|economic growth)\y' or coalesce(title,'') ~* '\yUK\y.*\y(GDP|gross domestic product|services output|economic growth)\y'
 or coalesce(source_name,'') ~* '\y(NYSE|New York Stock Exchange|US equities|US stocks|Wall Street)\y' or coalesce(title,'') ~* '\y(NYSE|New York Stock Exchange|US equities|US stocks|Wall Street)\y');
commit;
