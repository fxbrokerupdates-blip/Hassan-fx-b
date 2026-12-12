-- GOV.UK Atom update timestamps are not original publication dates.
-- Extract only recent same-host article links; the collector must use Content API first_published_at.
create or replace function public.news_engine_gov_candidates(p_source uuid,p_lease uuid,p_xml text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
if not exists(select 1 from fx_news_evidence.edge_sources e join fx_news_evidence.edge_config c on c.singleton and c.enabled where e.source_id=p_source and e.lease=p_lease and e.lease_until>=now() and e.host='www.gov.uk' and e.approved) then raise exception 'Invalid collector lease';end if;
if p_xml is null or octet_length(p_xml)>2000000 or p_xml~* '<!\s*(DOCTYPE|ENTITY)' or not xml_is_well_formed_document(p_xml) then raise exception 'Invalid Atom';end if;
with items as (
select distinct link from xmltable('/*[local-name()="feed"]/*[local-name()="entry"]' passing xmlparse(document p_xml) columns link text path '*[local-name()="link"][@rel="alternate" or not(@rel)]/@href',updated text path '*[local-name()="updated"]') where link~'^https://www\.gov\.uk/government/(news|speeches)/[a-z0-9-]+$' and updated~'^[0-9]{4}-[0-9]{2}-[0-9]{2}T' limit 30
), ranked as (
select i.link from items i order by exists(select 1 from public.news_articles a where a.original_url=i.link),i.link limit 3
)
select coalesce(jsonb_agg(link),'[]'::jsonb) into result from ranked;
return result;
end $fn$;
revoke all on function public.news_engine_gov_candidates(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.news_engine_gov_candidates(uuid,uuid,text) to service_role;
