begin;
-- A release can appear after its scheduled embargo. The feed timestamp must
-- be independently present, post-embargo, and no later than actual collection.
do $patch$
declare s text; marker text;
begin
 s:=pg_get_functiondef('public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)'::regprocedure);
 marker:='and ts=g.scheduled_at and collected_at>=g.scheduled_at';
 if strpos(s,marker)=0 then raise exception 'Expected ONS release gate checkpoint missing';end if;
 s:=replace(s,marker,'and ts>=g.scheduled_at and collected_at>=ts');
 execute s;
end $patch$;
-- GovInfo explicitly describes this collection as an archive from September 2008.
-- Preserve rights and evidence history, but deactivate the inappropriate live feed.
update fx_news_evidence.edge_sources set approved=false
where endpoint='https://www.govinfo.gov/rss/gaoreports.xml'
and last_success is null and last_status='No current valid feed items'
and (lease_until is null or lease_until<now());
update fx_news_evidence.feed_policies set active=false
where endpoint='https://www.govinfo.gov/rss/gaoreports.xml';
update fx_news_evidence.rights_manifest
set decision='review_required',publication_format='none',
commercial_scope='Historical GAO archive only; GovInfo describes collection as the archive as of September 19, 2008. Unsuitable for live news; retain previous rights evidence and do not schedule collection.',
access_restrictions='Do not activate as a live news feed; https://www.govinfo.gov/app/collection/gaoreports'
where domain='govinfo.gov' and endpoint='https://www.govinfo.gov/rss/gaoreports.xml';
commit;