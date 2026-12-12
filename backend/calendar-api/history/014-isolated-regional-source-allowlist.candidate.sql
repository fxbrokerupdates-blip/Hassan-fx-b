-- CANDIDATE ONLY. Isolated project uunqgrxixpbahftmdigc; never original production database.
-- Do not execute until an independent archive restore and deployed reader compatibility are verified.
-- This widens a source validation constraint only; no data deletion or table replacement.
BEGIN;
ALTER TABLE public.fx_calendar_official_archive ADD CONSTRAINT fx_calendar_official_archive_provider_v2 CHECK(CASE provider
 WHEN 'BEA' THEN currency='USD' AND source_url LIKE 'https://www.bea.gov/%'
 WHEN 'BLS' THEN currency='USD' AND source_url LIKE 'https://www.bls.gov/%'
 WHEN 'ONS' THEN currency='GBP' AND source_url LIKE 'https://www.ons.gov.uk/%'
 WHEN 'Eurostat' THEN currency='EUR' AND source_url LIKE 'https://ec.europa.eu/%'
 WHEN 'Reserve Bank of Australia' THEN currency='AUD' AND source_url LIKE 'https://www.rba.gov.au/%'
 WHEN 'Australian Bureau of Statistics' THEN currency='AUD' AND source_url LIKE 'https://www.abs.gov.au/%'
 WHEN 'Bank of Canada' THEN currency='CAD' AND source_url LIKE 'https://www.bankofcanada.ca/%'
 WHEN 'National Bureau of Statistics of China' THEN currency='CNY' AND source_url LIKE 'https://www.stats.gov.cn/%'
 WHEN 'Stats NZ' THEN currency='NZD' AND source_url ~ '^https://www[.]stats[.]govt[.]nz/information-releases/consumers-price-index-(march|june|september|december)-[0-9]{4}-quarter/$'
 WHEN 'Statistics Bureau of Japan' THEN currency='JPY' AND source_url ~ '^https://www[.]stat[.]go[.]jp/info/mail/pdf/[0-9]{8}_no[0-9]+[.]pdf$'
 WHEN 'Swiss Federal Statistical Office' THEN currency='CHF' AND source_url ~ '^https://www[.]bfs[.]admin[.]ch/en/newnsb/[A-Za-z0-9_-]+$'
 ELSE false END);
ALTER TABLE public.fx_calendar_official_archive DROP CONSTRAINT fx_calendar_official_archive_check1;
COMMIT;
-- RLS, grants, sequence, append function and existing observations remain unchanged.
