begin;
-- Release-day correction: explicitly authorize only ONS's official labour release
-- title/link metadata under its OGL feed terms. No blanket publication grant.
do $patch$
begin
 update fx_news_evidence.rapid_source_policies p set title_pattern='^(GDP monthly estimate, UK|UK trade|Index of Production, UK|UK Labour Market): [A-Za-z]+ [0-9]{4}$',high_pattern='^UK Labour Market: [A-Za-z]+ [0-9]{4}$',reviewed_at=now()
 where p.endpoint='https://www.ons.gov.uk/releasecalendar?highlight=true&limit=10&page=1&release-type=type-published&rss=&sort=date-newest'
 and p.organization='Office for National Statistics' and p.rights_url='https://www.ons.gov.uk/help/terms-conditions'
 and p.title_pattern='^(GDP monthly estimate, UK|UK trade|Index of Production, UK): [A-Za-z]+ [0-9]{4}$' and p.enabled
 and exists(select 1 from fx_news_evidence.feed_policies f where f.endpoint=p.endpoint and f.active and f.organization=p.organization and f.rights_url=p.rights_url);
 if not found then raise exception 'Expected ONS rapid policy checkpoint missing';end if;
end $patch$;
do $patch$
declare s text; marker text;
begin
 s:=pg_get_functiondef('public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)'::regprocedure);
 marker:='if e.host not in (''www.federalregister.gov'',''www.censtatd.gov.hk'',''www.treasury.govt.nz'',''www.bls.gov'') and rp.endpoint is not null';
 if strpos(s,marker)=0 then raise exception 'Rapid collector checkpoint missing';end if;
 s:=replace(s,marker,marker||$m$ and (e.host<>'www.ons.gov.uk' or ttl!~* '^UK Labour Market:' or exists(select 1 from fx_news_evidence.scheduled_releases g where g.publisher='ONS' and g.indicator='labour' and g.original_url=url and g.endpoint=e.endpoint and not g.cancelled and g.schedule_evidence_hash~'^[a-f0-9]{64}$' and ts=g.scheduled_at and collected_at>=g.scheduled_at))$m$);
 execute s;
 -- Record actual receipt directly in the release ledger only from exact fresh,
 -- hash-backed headline evidence; never manufacture a source timestamp.
 s:=pg_get_functiondef('fx_news_evidence.sync_release_receipts()'::regprocedure);
 marker:=' update fx_news_evidence.scheduled_releases g set evidence_verified_at=';
 if strpos(s,marker)=0 then raise exception 'Receipt sync checkpoint missing';end if;
 s:=replace(s,marker,$m$ update fx_news_evidence.scheduled_releases g set first_receipt_at=h.source_fetch_completed_at,actual_source_published_at=h.original_published_at
 from public.news_live_headlines h join fx_news_evidence.edge_sources e on e.source_id=h.source_id
 where g.publisher='ONS' and g.original_url=h.original_url and g.endpoint=e.endpoint and not g.cancelled
 and h.visible and not h.is_reobserved and h.evidence_sha256~'^[a-f0-9]{64}$'
 and h.original_published_at>=g.scheduled_at and h.source_fetch_completed_at>=h.original_published_at and h.source_fetch_completed_at<=h.received_at
 and g.first_receipt_at is null;
$m$||marker);
 execute s;
end $patch$;
commit;