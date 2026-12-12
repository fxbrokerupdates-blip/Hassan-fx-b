begin;
create table if not exists fx_news_evidence.aggregator_state(
 singleton boolean primary key default true check(singleton), enabled boolean not null default true,
 cursor integer not null default 0 check(cursor between 0 and 5), next_due timestamptz not null default now(),
 lease uuid, lease_until timestamptz, failures integer not null default 0, last_status integer, last_success timestamptz
);
insert into fx_news_evidence.aggregator_state(singleton) values(true) on conflict do nothing;
create table if not exists fx_news_evidence.aggregator_articles(
 url_hash text primary key, url text not null check(length(url)<=2048),
 domain text not null, seen_at timestamptz not null, first_received timestamptz not null default now(),
 last_received timestamptz not null default now(), language text, source_country text,
 topic text not null, title_fingerprint text, provider text not null default 'GDELT Project',
 constraint gdelt_only check(provider='GDELT Project')
);
create index if not exists aggregator_recent_idx on fx_news_evidence.aggregator_articles(last_received,domain);
create table if not exists fx_news_evidence.aggregator_runs(
 id bigint generated always as identity primary key, finished_at timestamptz not null default now(),
 topic text not null,http_status integer, status text not null, retrieved int not null default 0,
 accepted int not null default 0, inserted int not null default 0, response_bytes int not null default 0
);
alter table fx_news_evidence.aggregator_state enable row level security;
alter table fx_news_evidence.aggregator_articles enable row level security;
alter table fx_news_evidence.aggregator_runs enable row level security;
revoke all on fx_news_evidence.aggregator_state,fx_news_evidence.aggregator_articles,fx_news_evidence.aggregator_runs from public,anon,authenticated;
grant select,update on fx_news_evidence.aggregator_state to service_role;
grant select,insert,update on fx_news_evidence.aggregator_articles to service_role;
grant insert on fx_news_evidence.aggregator_runs to service_role;
grant usage on sequence fx_news_evidence.aggregator_runs_id_seq to service_role;
create or replace function public.news_aggregator_claim(p_token text) returns jsonb
language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j fx_news_evidence.aggregator_state%rowtype;
begin
 if p_token is null or length(p_token)<>64 or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled and token=p_token) then raise exception 'Unauthorized' using errcode='42501';end if;
 update fx_news_evidence.aggregator_state set lease=gen_random_uuid(),lease_until=now()+interval '3 minutes'
 where singleton and enabled and next_due<=now() and (lease_until is null or lease_until<now()) returning * into j;
 if not found then return null;end if;
 return jsonb_build_object('lease',j.lease,'cursor',j.cursor);
end $fn$;
create or replace function public.news_aggregator_finish(p_lease uuid,p_http int,p_rows jsonb,p_bytes int,p_retry int) returns jsonb
language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j fx_news_evidence.aggregator_state%rowtype;topic text; n int:=0; a int:=0; b int:=0; st text;delay int;
begin
 select * into j from fx_news_evidence.aggregator_state where singleton and enabled and lease=p_lease and lease_until>=now() for update;
 if not found or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then raise exception 'Invalid lease';end if;
 topic:=(array['central_banks','forex','commodities','inflation','regulation','markets'])[j.cursor+1];
 if p_http=200 and jsonb_typeof(p_rows)='array' and jsonb_array_length(p_rows)<=250 and p_bytes between 0 and 2000000 then
 n:=jsonb_array_length(p_rows);
 with extracted as (
 select x.url,x.domain,x.seen_at,x.language,x.source_country,x.title_fingerprint
 from jsonb_to_recordset(p_rows) x(url text,domain text,seen_at text,language text,source_country text,title_fingerprint text)
 where length(x.url) between 12 and 2048 and x.url~'^https?://[A-Za-z0-9.-]+\.[A-Za-z]{2,}(/[^[:space:]<>]*)?$' and x.url!~'[[:cntrl:]@\\]'
 and lower(regexp_replace(substring(x.url from '^https?://([A-Za-z0-9.-]+)(/|$)'),'^www\.',''))=x.domain
 and x.domain~'^[a-z0-9.-]+\.[a-z]{2,}$' and x.domain!~'\.(local|internal|test|invalid|example)$'
 and x.seen_at~'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
 and pg_input_is_valid(x.seen_at,'timestamp with time zone')
 ), clean as materialized (
 select distinct on(url) * from extracted where seen_at::timestamptz between now()-interval '7 days' and now()+interval '5 minutes' order by url,seen_at desc
 ), changed as (
 insert into fx_news_evidence.aggregator_articles(url_hash,url,domain,seen_at,language,source_country,topic,title_fingerprint)
 select encode(sha256(convert_to(url,'UTF8')),'hex'),url,domain,seen_at::timestamptz,left(language,60),left(source_country,80),topic,case when title_fingerprint~'^[a-f0-9]{64}$' then title_fingerprint end from clean
 on conflict(url_hash) do update set last_received=now() returning (xmax=0) as added
 )
 select count(*),count(*) filter(where added) into a,b from changed;
 st:='success';
 update fx_news_evidence.aggregator_state set cursor=(cursor+1)%6,next_due=now()+interval '15 minutes',lease=null,lease_until=null,failures=0,last_status=200,last_success=now() where singleton;
 else
 st:=case when p_http in (401,403) then 'restricted' else 'retry' end;
 delay:=greatest(900,least(86400,900*power(2,least(6,j.failures))::int),coalesce(p_retry,0));
 update fx_news_evidence.aggregator_state set enabled=(st<>'restricted'),next_due=now()+make_interval(secs=>delay::double precision),lease=null,lease_until=null,failures=failures+1,last_status=p_http where singleton;
 end if;
 insert into fx_news_evidence.aggregator_runs(topic,http_status,status,retrieved,accepted,inserted,response_bytes) values(topic,p_http,st,n,a,b,greatest(0,least(2000000,coalesce(p_bytes,0))));
 return jsonb_build_object('status',st,'retrieved',n,'accepted',a,'inserted',b);
end $fn$;
revoke all on function public.news_aggregator_claim(text),public.news_aggregator_finish(uuid,int,jsonb,int,int) from public,anon,authenticated;
grant execute on function public.news_aggregator_claim(text),public.news_aggregator_finish(uuid,int,jsonb,int,int) to service_role;
create or replace function fx_news_evidence.invoke_aggregator() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare c fx_news_evidence.edge_config%rowtype;r record;
begin
 if not pg_try_advisory_xact_lock(820005004) then return '{"status":"busy"}';end if;
 select * into c from fx_news_evidence.edge_config where singleton and enabled;
 if not found or not exists(select 1 from fx_news_evidence.aggregator_state where singleton and enabled and next_due<=now()) then return '{"status":"not_due"}';end if;
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','25000');
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
 select * into r from fx_calendar_transport.http_post(regexp_replace(c.invoke_url,'/fx-news-safe-collector$','/fx-news-gdelt'),jsonb_build_object('token',c.token)::text,'application/json');
 perform fx_calendar_transport.http_reset_curlopt();
 return jsonb_build_object('http_status',r.status);
 exception when others then perform fx_calendar_transport.http_reset_curlopt();return '{"status":"transport_failed"}';
end $fn$;
revoke all on function fx_news_evidence.invoke_aggregator() from public,anon,authenticated,service_role;
commit;