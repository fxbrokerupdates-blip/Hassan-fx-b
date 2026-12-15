begin;
-- Apply the release ledger to the document worker too, including queued
-- articles collected before a schedule revision or cancellation.
do $patch$
declare s text; marker text;
begin
 s:=pg_get_functiondef('fx_news_evidence.stage_bls_macro_reports(integer)'::regprocedure);
 marker:='and fx_news_evidence.bls_document_retry_due(a.id)';
 if strpos(s,marker)=0 then raise exception 'BLS document worker checkpoint missing';end if;
 s:=replace(s,marker,$m$ and not exists(select 1 from fx_news_evidence.scheduled_releases g where g.publisher='BLS' and g.original_url=a.original_url and (g.cancelled or g.scheduled_at>now())) $m$||marker);
 marker:='if why is null and policy is not null then';
 if strpos(s,marker)=0 then raise exception 'BLS reporting checkpoint missing';end if;
 s:=replace(s,marker,$m$if why is null and policy is not null and exists(select 1 from fx_news_evidence.scheduled_releases g where g.publisher='BLS' and g.original_url=item.original_url and (g.cancelled or verified_ts<g.scheduled_at or (g.reference_period<>'unconfirmed' and (period is null or g.reference_period is distinct from to_char(to_date('01 '||period[1]||' '||period[2],'DD Month YYYY'),'YYYY-MM'))))) then why:='bls_macro_schedule_identity_mismatch';end if;
 if why is null and policy is not null then$m$);
 execute s;
end $patch$;
-- Retain a bounded, non-content diagnostic of feed filtering in the existing
-- run log, without changing the stable status used by release-aware recovery.
do $patch$
declare s text; marker text;
begin
 s:=pg_get_functiondef('public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)'::regprocedure);
 marker:='sample_title text; sample_url text;';
 if strpos(s,marker)=0 then raise exception 'Collector diagnostics checkpoint missing';end if;
 s:=replace(s,marker,marker||' inspected int:=0; bad_metadata int:=0; scope_rejected int:=0; bad_date int:=0; outside_window int:=0;');
 s:=replace(s,'ttl:=btrim(regexp_replace','inspected:=inspected+1; ttl:=btrim(regexp_replace');
 s:=replace(s,'item.published!~* ''(GMT|UTC|EST|EDT|Z|[+-][0-9]{2}:?[0-9]{2})$'' then continue;','item.published!~* ''(GMT|UTC|EST|EDT|Z|[+-][0-9]{2}:?[0-9]{2})$'' then bad_metadata:=bad_metadata+1;continue;');
 s:=replace(s,'(pol.title_pattern is not null and ttl!~*pol.title_pattern) then continue;','(pol.title_pattern is not null and ttl!~*pol.title_pattern) then scope_rejected:=scope_rejected+1;continue;');
 s:=replace(s,'begin ts:=item.published::timestamptz;exception when others then continue;end;','begin ts:=item.published::timestamptz;exception when others then bad_date:=bad_date+1;continue;end;');
 s:=replace(s,'if ts<now()-interval ''30 days'' or ts>now()+interval ''5 minutes'' then continue;end if;','if ts<now()-interval ''30 days'' or ts>now()+interval ''5 minutes'' then outside_window:=outside_window+1;continue;end if;');
 marker:='valid,added,dup,added,failure);';
 if strpos(s,marker)=0 then raise exception 'Collector run log checkpoint missing';end if;
 s:=replace(s,marker,$m$valid,added,dup,added,case when failure='No current valid feed items' then failure||'; inspected='||inspected||'; bad_metadata='||bad_metadata||'; scope_rejected='||scope_rejected||'; bad_date='||bad_date||'; outside_window='||outside_window||'; other_rejected='||greatest(0,inspected-bad_metadata-scope_rejected-bad_date-outside_window) else failure end);$m$);
 execute s;
end $patch$;
commit;