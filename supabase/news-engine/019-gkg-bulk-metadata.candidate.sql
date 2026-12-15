begin;
create table fx_news_evidence.gkg_state(singleton boolean primary key default true check(singleton), enabled boolean not null default true, next_due timestamptz not null default now(), lease uuid, lease_until timestamptz, failures integer not null default 0,last_file text,last_success timestamptz);
insert into fx_news_evidence.gkg_state(singleton) values(true);
create table fx_news_evidence.gkg_runs(file_key text primary key check(file_key~'^[0-9]{14}$'), scanned int not null, matched int not null, accepted int not null, inserted int not null, compressed_bytes int not null, finished_at timestamptz not null default now());
alter table fx_news_evidence.gkg_state enable row level security;
alter table fx_news_evidence.gkg_runs enable row level security;
revoke all on fx_news_evidence.gkg_state,fx_news_evidence.gkg_runs from public,anon,authenticated;
grant select,update on fx_news_evidence.gkg_state to service_role;
grant select,insert on fx_news_evidence.gkg_runs to service_role;
create function public.news_gkg_claim(p_token text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j fx_news_evidence.gkg_state%rowtype;
begin
if p_token is null or length(p_token)<>64 or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled and token=p_token) then raise exception 'Unauthorized' using errcode='42501';end if;
update fx_news_evidence.gkg_state set lease=gen_random_uuid(),lease_until=now()+interval '4 minutes' where singleton and enabled and next_due<=now() and (lease_until is null or lease_until<now()) returning * into j;
if not found then return null;end if;
return jsonb_build_object('lease',j.lease,'last_file',j.last_file);
end $fn$;
create function public.news_gkg_finish(p_lease uuid,p_file text,p_status text,p_scanned int,p_matched int,p_bytes int,p_rows jsonb,p_retry int) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j fx_news_evidence.gkg_state%rowtype;a int:=0;b int:=0;delay int;
begin
select * into j from fx_news_evidence.gkg_state where singleton and enabled and lease=p_lease and lease_until>=now() for update;
if not found or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then raise exception 'Invalid lease';end if;
if p_status='unchanged' then
update fx_news_evidence.gkg_state set lease=null,lease_until=null,next_due=now()+interval '15 minutes' where singleton;
return '{"status":"unchanged"}';
end if;
if p_status<>'ok' or p_file is null or p_file!~'^[0-9]{14}$' or p_scanned not between 0 and 50000 or p_matched not between 0 and p_scanned or p_bytes not between 1 and 12000000 or jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows)>1000 then
delay:=greatest(900,least(86400,900*power(2,least(6,j.failures))::int),coalesce(p_retry,0));
update fx_news_evidence.gkg_state set enabled=(p_status not in ('restricted')),lease=null,lease_until=null,failures=failures+1,next_due=now()+make_interval(secs=>delay::double precision) where singleton;
return jsonb_build_object('status',case when p_status='restricted' then 'restricted' else 'retry' end);
end if;
if exists(select 1 from fx_news_evidence.gkg_runs where file_key=p_file) then
update fx_news_evidence.gkg_state set lease=null,lease_until=null,next_due=now()+interval '15 minutes',last_file=p_file where singleton;
return '{"status":"replayed"}';
end if;
with extracted as materialized (
select distinct on(x.url) x.url,x.domain,x.seen_at from jsonb_to_recordset(p_rows) x(url text,domain text,seen_at text)
where length(x.url) between 12 and 2048 and x.url~'^https?://[A-Za-z0-9.-]+\.[A-Za-z]{2,}(/[^[:space:]<>]*)?$' and x.url!~'[[:cntrl:]@\\]'
and lower(regexp_replace(substring(x.url from '^https?://([A-Za-z0-9.-]+)(/|$)'),'^www\.',''))=x.domain
and x.domain~'^[a-z0-9.-]+\.[a-z]{2,}$' and x.domain!~'\.(local|internal|test|invalid|example)$'
and x.seen_at~'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' and pg_input_is_valid(x.seen_at,'timestamp with time zone') order by x.url,x.seen_at desc
),changed as (
insert into fx_news_evidence.aggregator_articles(url_hash,url,domain,seen_at,topic)
select encode(sha256(convert_to(url,'UTF8')),'hex'),url,domain,seen_at::timestamptz,'gkg_finance' from extracted
where seen_at::timestamptz between now()-interval '7 days' and now()+interval '30 minutes'
on conflict(url_hash) do update set last_received=now() returning (xmax=0) added
)
select count(*),count(*) filter(where added) into a,b from changed;
insert into fx_news_evidence.gkg_runs(file_key,scanned,matched,accepted,inserted,compressed_bytes) values(p_file,p_scanned,p_matched,a,b,p_bytes);
update fx_news_evidence.gkg_state set last_file=p_file,last_success=now(),failures=0,lease=null,lease_until=null,next_due=now()+interval '15 minutes' where singleton;
return jsonb_build_object('status','success','file',p_file,'scanned',p_scanned,'matched',p_matched,'accepted',a,'inserted',b);
end $fn$;
revoke all on function public.news_gkg_claim(text),public.news_gkg_finish(uuid,text,text,int,int,int,jsonb,int) from public,anon,authenticated;
grant execute on function public.news_gkg_claim(text),public.news_gkg_finish(uuid,text,text,int,int,int,jsonb,int) to service_role;
create function fx_news_evidence.invoke_gkg() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare c fx_news_evidence.edge_config%rowtype;r record;
begin
if not pg_try_advisory_xact_lock(820005005) then return '{"status":"busy"}';end if;
select * into c from fx_news_evidence.edge_config where singleton and enabled;
if not found or not exists(select 1 from fx_news_evidence.gkg_state where singleton and enabled and next_due<=now()) then return '{"status":"not_due"}';end if;
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','40000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into r from fx_calendar_transport.http_post(regexp_replace(c.invoke_url,'/fx-news-safe-collector$','/fx-news-gkg'),jsonb_build_object('token',c.token)::text,'application/json');
perform fx_calendar_transport.http_reset_curlopt();
return jsonb_build_object('http_status',r.status);
exception when others then perform fx_calendar_transport.http_reset_curlopt();return '{"status":"transport_failed"}';
end $fn$;
revoke all on function fx_news_evidence.invoke_gkg() from public,anon,authenticated,service_role;
commit;