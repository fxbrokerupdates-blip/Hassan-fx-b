begin;
-- Skip alternate calendar / dataset URLs for an already approved release.
-- Never remove a published article or modify its figures automatically.
do $fix$
declare s text; old_marker text:='and not exists(select 1 from fx_news_evidence.approved_reporting r where r.article_id=a0.id)';
begin
 s:=pg_get_functiondef('public.news_ons_document_claim(uuid,uuid)'::regprocedure);
 if strpos(s,old_marker)=0 then raise exception 'ONS claim checkpoint changed';end if;
 s:=replace(s,old_marker,old_marker||'
 and not exists(select 1 from public.news_articles b join fx_news_evidence.approved_reporting ar on ar.article_id=b.id
 where b.id<>a0.id and b.source_id=a0.source_id and regexp_replace(b.original_url,''timeseries$'','''')=regexp_replace(a0.original_url,''timeseries$'',''''))');
 execute s;
end $fix$;
update public.news_articles a set needs_review_reason='Potential duplicate event: ONS alternate calendar or dataset URL; existing approved release requires editorial revision review'
where a.status='pending_review' and not a.is_sample and a.original_url~'^https://www[.]ons[.]gov[.]uk/releases/(gdpmonthlyestimateuk|indexofproductionuk|uktrade)[a-z]+[0-9]{4}(timeseries)?$'
and exists(select 1 from public.news_articles b join fx_news_evidence.approved_reporting r on r.article_id=b.id where b.id<>a.id and b.source_id=a.source_id and regexp_replace(b.original_url,'timeseries$','')=regexp_replace(a.original_url,'timeseries$',''));
commit;