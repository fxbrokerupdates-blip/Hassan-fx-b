-- Apply only after verifying the twelve local WebP assets on the production domain.
-- Private trigger only; no change to existing editorial or publication privileges.
begin;
create or replace function fx_news_evidence.assign_reference_photo()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $fn$
declare k text; t text:=coalesce(new.title,''); s text:=coalesce(new.source_name,'');
begin
 if new.status is distinct from 'published' or new.is_sample is distinct from false or nullif(btrim(new.featured_image_url),'') is not null then return new; end if;
 k:=case
 when s ~* '\mSEC\M|Securities and Exchange Commission' then 'sec'
 when s ~* 'Federal Reserve|\mFOMC\M|\mFed\M' then 'fed'
 when s ~* 'Bank of Canada' then 'boc'
 when s ~* 'International Trade Administration|Trade Representative|Trade Remedies Authority' then 'trade'
 when t ~* '\mSEC\M|Securities and Exchange Commission' then 'sec'
 when t ~* 'Federal Reserve|\mFOMC\M|\mFed\M' then 'fed'
 when t ~* 'Bank of Canada' then 'boc'
 when t ~* '\m(gold|XAUUSD|precious metals)\M' then 'gold'
 when t ~* '\m(oil|crude|WTI|Brent|petroleum)\M' then 'oil'
 when t ~* '\m(tariffs?|international trade|trade review|shipping|exports?|imports?|antidumping|anti-dumping|countervailing|trade deficit|trade agreement|trade committee|trade checks)\M' then 'trade'
 else null end;
 if k is not null then new.featured_image_url:='https://www.forexbrokerupdates.com/pages/images/editorial/'||k||'-960.webp'; end if;
 return new;
end $fn$;
revoke all on function fx_news_evidence.assign_reference_photo() from public,anon,authenticated,service_role;
drop trigger if exists fx_news_assign_reference_photo on public.news_articles;
create trigger fx_news_assign_reference_photo before insert or update of status,title,source_name,featured_image_url on public.news_articles for each row execute function fx_news_evidence.assign_reference_photo();
-- Trigger-based backfill of eligible published articles only. Never replace editorial images.
update public.news_articles set featured_image_url=null where status='published' and not is_sample and nullif(btrim(featured_image_url),'') is null and (coalesce(source_name,'')~* '\mSEC\M|Securities and Exchange Commission|Federal Reserve|\mFOMC\M|\mFed\M|Bank of Canada|International Trade Administration|Trade Representative|Trade Remedies Authority' or coalesce(title,'')~* '\mSEC\M|Securities and Exchange Commission|Federal Reserve|\mFOMC\M|\mFed\M|Bank of Canada|\m(gold|XAUUSD|precious metals|oil|crude|WTI|Brent|petroleum|tariffs?|international trade|trade review|shipping|exports?|imports?|antidumping|anti-dumping|countervailing|trade deficit|trade agreement|trade committee|trade checks)\M');
commit;
