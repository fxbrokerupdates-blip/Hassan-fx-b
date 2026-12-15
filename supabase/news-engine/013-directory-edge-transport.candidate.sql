-- Replace database-to-directory HTTP with authenticated fixed-host Edge worker.
begin;
alter table fx_news_evidence.directory_plan add column if not exists lease uuid,add column if not exists lease_until timestamptz;
-- The earlier transport error occurred before the request, not at the directory.
update fx_news_evidence.directory_plan set next_due=now(),state='pending',failures=0 where state='retry' and last_http is null and last_result->>'status'='transport_or_parse_failure';
grant usage on schema fx_news_evidence to service_role;
grant select,update on fx_news_evidence.directory_plan to service_role;
grant select,insert on fx_news_evidence.directory_batches,fx_news_evidence.directory_identities,fx_news_evidence.organizations to service_role;
grant execute on function fx_news_evidence.import_directory_batch(text,text,text,jsonb) to service_role;
create or replace function public.news_engine_directory_claim(p_token text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
if p_token is null or length(p_token)<>64 or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled and token=p_token) then raise exception 'Not authorized' using errcode='42501';end if;
if not pg_try_advisory_xact_lock(820005002) then return null;end if;
if exists(select 1 from fx_news_evidence.directory_plan where (state='retry' and last_http=429 and next_due>now()) or (state='restricted' and last_http in (401,403)) or lease_until>=now()) then return null;end if;
with due as (select batch_key from fx_news_evidence.directory_plan where state in ('pending','retry') and next_due<=now() order by ordinal limit 1 for update skip locked),
claimed as (update fx_news_evidence.directory_plan p set lease=gen_random_uuid(),lease_until=now()+interval '3 minutes' from due where p.batch_key=due.batch_key returning p.batch_key,p.query_url,p.lease)
select to_jsonb(claimed) into result from claimed;
return result;
end $fn$;
create or replace function public.news_engine_directory_finish(p_key text,p_lease uuid,p_http integer,p_rows jsonb,p_retry_after integer)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare job fx_news_evidence.directory_plan%rowtype; stats jsonb; wait_seconds int;
begin
select * into job from fx_news_evidence.directory_plan where batch_key=p_key and lease=p_lease and lease_until>=now() for update;
if not found or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then raise exception 'Invalid lease';end if;
if p_http=200 then
if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows)>250 or exists(select 1 from jsonb_array_elements(p_rows) r where r->>'external_id' !~ '^Q[0-9]+$' or (r->>'category') is distinct from job.category) then raise exception 'Invalid directory payload';end if;
stats:=fx_news_evidence.import_directory_batch(job.batch_key,'wikidata',job.query_url,p_rows);
update fx_news_evidence.directory_plan set state='complete',last_http=200,last_checked=now(),last_result=stats,lease=null,lease_until=null where batch_key=p_key;
if jsonb_array_length(p_rows)<250 then update fx_news_evidence.directory_plan set state='skipped',last_result='{"reason":"directory_page_exhausted"}' where class_id=job.class_id and page_offset>job.page_offset and state='pending';end if;
return stats||jsonb_build_object('status','complete');
elsif p_http in (401,403,404) or p_http between 300 and 399 or coalesce(p_retry_after,0)>2592000 then
update fx_news_evidence.directory_plan set state='restricted',last_http=p_http,last_checked=now(),failures=failures+1,lease=null,lease_until=null where batch_key=p_key;
return jsonb_build_object('status','restricted','http',p_http);
else
wait_seconds:=greatest(coalesce(p_retry_after,0),least(86400,900*power(2,least(6,job.failures))::int));
update fx_news_evidence.directory_plan set state='retry',last_http=p_http,last_checked=now(),failures=failures+1,next_due=now()+make_interval(secs=>wait_seconds),lease=null,lease_until=null where batch_key=p_key;
return jsonb_build_object('status','retry','http',p_http,'retry_after_seconds',wait_seconds);
end if;
end $fn$;
revoke all on function public.news_engine_directory_claim(text),public.news_engine_directory_finish(text,uuid,integer,jsonb,integer) from public,anon,authenticated;
grant execute on function public.news_engine_directory_claim(text),public.news_engine_directory_finish(text,uuid,integer,jsonb,integer) to service_role;
-- Keep previously named private entrypoint but only invoke the fixed internal Edge URL.
create or replace function fx_news_evidence.discover_directory_next()
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare c fx_news_evidence.edge_config%rowtype; r record;
begin
if not pg_try_advisory_xact_lock(820005003) then return '{"status":"busy"}';end if;
select * into c from fx_news_evidence.edge_config where singleton and enabled;
if not found or c.invoke_url is null then return '{"status":"paused"}';end if;
if not exists(select 1 from fx_news_evidence.directory_plan where state in ('pending','retry') and next_due<=now()) then return '{"status":"no_due_batch"}';end if;
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','25000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into r from fx_calendar_transport.http_post(regexp_replace(c.invoke_url,'/fx-news-safe-collector$','/fx-news-directory-worker'),jsonb_build_object('token',c.token)::text,'application/json');
perform fx_calendar_transport.http_reset_curlopt();
return jsonb_build_object('http_status',r.status);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();
return '{"status":"transport_failed"}';
end $fn$;
revoke all on function fx_news_evidence.discover_directory_next() from public,anon,authenticated,service_role;
commit;