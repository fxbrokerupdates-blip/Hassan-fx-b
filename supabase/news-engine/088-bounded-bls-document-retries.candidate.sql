begin;
-- Every document request is recorded; only narrowly classified temporary failures retry.
create table fx_news_evidence.bls_document_attempts(
 id bigint generated always as identity primary key,
 article_id uuid not null references public.news_articles(id),
 checked_at timestamptz not null default clock_timestamp(),
 outcome text not null,
 check(length(outcome) between 1 and 100)
);
create index bls_document_attempts_article_idx on fx_news_evidence.bls_document_attempts(article_id,checked_at desc);
create index bls_document_attempts_time_idx on fx_news_evidence.bls_document_attempts(checked_at);
alter table fx_news_evidence.bls_document_attempts enable row level security;
revoke all on fx_news_evidence.bls_document_attempts from public,anon,authenticated,service_role;
create or replace function fx_news_evidence.bls_document_retry_due(p_article uuid)
returns boolean language sql stable security invoker set search_path=pg_catalog as $fn$
select not exists(select 1 from fx_news_evidence.auto_reporting_attempts t where t.article_id=p_article)
or exists(select 1 from fx_news_evidence.auto_reporting_attempts t where t.article_id=p_article and t.state='review' and t.reason='bls_macro_temporary_transport' and t.checked_at<=now()-interval '5 minutes'
and (select count(*) from fx_news_evidence.bls_document_attempts z where z.article_id=p_article)<3)
$fn$;
revoke all on function fx_news_evidence.bls_document_retry_due(uuid) from public,anon,authenticated,service_role;
do $gate$
declare s text; old_pred text:='not exists(select 1 from fx_news_evidence.auto_reporting_attempts t where t.article_id=a.id)';
old_quota text:='from fx_news_evidence.auto_reporting_attempts where checked_at>=date_trunc(''day'',now() at time zone ''UTC'') at time zone ''UTC'' and reason like ''bls_macro_%''';
old_status text:='if doc.status<>200 or doc.content_type not ilike ''%text/html%'' or octet_length(doc.content)>2000000 then why:=''bls_macro_source_unavailable'';';
old_attempt text:='on conflict(article_id) do nothing;';
marker text:='insert into fx_news_evidence.auto_reporting_attempts(article_id,state,reason)';
begin
 s:=pg_get_functiondef('fx_news_evidence.stage_bls_macro_reports(integer)'::regprocedure);
 if strpos(s,old_pred)=0 or strpos(s,old_quota)=0 or strpos(s,old_status)=0 or strpos(s,marker)=0 then raise exception 'BLS retry checkpoint changed';end if;
 s:=replace(s,old_pred,'fx_news_evidence.bls_document_retry_due(a.id)');
 s:=replace(s,old_quota,'from fx_news_evidence.bls_document_attempts where checked_at>=date_trunc(''day'',now() at time zone ''UTC'') at time zone ''UTC''');
 s:=replace(s,old_status,'if doc.status in (404,408,500,502,503,504) then why:=''bls_macro_temporary_transport''; elsif doc.status<>200 or doc.content_type not ilike ''%text/html%'' or octet_length(doc.content)>2000000 then why:=''bls_macro_source_unavailable'';');
 -- Retain any preexisting daily count when this migration is applied.
 s:=replace(s,marker,'insert into fx_news_evidence.bls_document_attempts(article_id,outcome) values(item.id,coalesce(why,policy,''bls_macro_review'')); '||marker);
 -- Only the attempt-row insert is changed; approved evidence and public URL dedup remain immutable.
 s:=replace(s,'coalesce(why,policy,''bls_macro_review'')) on conflict(article_id) do nothing;','coalesce(why,policy,''bls_macro_review'')) on conflict(article_id) do update set state=excluded.state,reason=excluded.reason,checked_at=clock_timestamp();');
 if strpos(s,'do update set state=excluded.state,reason=excluded.reason,checked_at=clock_timestamp()')=0 then raise exception 'BLS retry persistence checkpoint changed';end if;
 execute s;
end $gate$;
insert into fx_news_evidence.bls_document_attempts(article_id,checked_at,outcome)
select article_id,checked_at,reason from fx_news_evidence.auto_reporting_attempts where reason like 'bls_macro_%';
commit;