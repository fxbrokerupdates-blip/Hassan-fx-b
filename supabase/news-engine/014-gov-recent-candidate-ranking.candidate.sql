-- Keep original publication verification; choose newest feed entries instead of alphabetic URL order.
begin;
create or replace function public.news_engine_gov_candidates(p_source uuid,p_lease uuid,p_xml text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
if not exists(select 1 from fx_news_evidence.edge_sources e join fx_news_evidence.edge_config c on c.singleton and c.enabled where e.source_id=p_source and e.lease=p_lease and e.lease_until>=now() and e.host='www.gov.uk' and e.approved) then raise exception 'Invalid collector lease';end if;
if p_xml is null or octet_length(p_xml)>2000000 or p_xml~* '<!\s*(DOCTYPE|ENTITY)' or not xml_is_well_formed_document(p_xml) then raise exception 'Invalid Atom';end if;
with extracted as (
 select link,case when updated~'^[0-9]{4}-[0-9]{2}-[0-9]{2}T' and pg_input_is_valid(updated,'timestamp with time zone') then updated::timestamptz end stamp
 from xmltable('/*[local-name()="feed"]/*[local-name()="entry"]' passing xmlparse(document p_xml) columns link text path '*[local-name()="link"][@rel="alternate" or not(@rel)]/@href',updated text path '*[local-name()="updated"]')
 where link~'^https://www\.gov\.uk/government/(news|speeches)/[a-z0-9-]+$' limit 100
), items as (
 select link,max(stamp) stamp from extracted where stamp between now()-interval '30 days' and now()+interval '5 minutes' group by link
), ranked as (
 select i.link,i.stamp from items i order by exists(select 1 from public.news_articles a where a.original_url=i.link),i.stamp desc,i.link limit 3
)
select coalesce(jsonb_agg(link order by stamp desc,link),'[]'::jsonb) into result from ranked;
return result;
end $fn$;
revoke all on function public.news_engine_gov_candidates(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.news_engine_gov_candidates(uuid,uuid,text) to service_role;
commit;