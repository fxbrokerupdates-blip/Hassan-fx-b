begin;
-- Only reviewed manifest feeds with a transport-only failure are eligible.
-- No retry of explicit robots/HTTP denials and no arbitrary URL RPC.
create table fx_news_evidence.host_collection_attempts(
 source_id uuid primary key references public.news_sources(id),
 lease uuid not null,claimed_at timestamptz not null default now(),
 finished_at timestamptz,last_result text
);
alter table fx_news_evidence.host_collection_attempts enable row level security;
revoke all on fx_news_evidence.host_collection_attempts from public,anon,authenticated,service_role;
grant select,insert,update on fx_news_evidence.host_collection_attempts to service_role;
create function public.news_host_collection_claim() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
 if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then return '[]';end if;
 if not pg_try_advisory_xact_lock(788640231) then return '[]';end if;
 with due as(
 select distinct on(e.host) e.source_id,e.next_due
 from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id)
 join fx_news_evidence.feed_policies p using(endpoint)
 left join fx_news_evidence.host_collection_attempts a using(source_id)
 where e.approved and p.active and r.commercial_use_approved and r.verification_status='unavailable'
 and r.rights_url=p.rights_url and r.organization=p.organization
 and e.last_status='transport_failed' and r.http_status is null
 and (e.lease_until is null or e.lease_until<now())
 and (a.source_id is null or (e.next_due<=now() and a.claimed_at<now()-interval '1 hour'))
 and not exists(select 1 from fx_news_evidence.edge_sources busy where busy.host=e.host and busy.lease_until>=now())
 order by e.host,e.next_due,e.source_id
 ), chosen as(select source_id from due order by next_due,source_id limit 10),
 claimed as(
 update fx_news_evidence.edge_sources e set lease=gen_random_uuid(),lease_until=now()+interval '10 minutes'
 from chosen c where e.source_id=c.source_id returning e.source_id,e.endpoint,e.lease
 ), tracked as(
 insert into fx_news_evidence.host_collection_attempts(source_id,lease) select source_id,lease from claimed
 on conflict(source_id) do update set lease=excluded.lease,claimed_at=now(),finished_at=null,last_result=null returning source_id
 )
 select coalesce(jsonb_agg(to_jsonb(c)),'[]') into result from claimed c join tracked t using(source_id);
 return result;
end $fn$;
create function public.news_host_collection_finish(p_source uuid,p_lease uuid,p_status text,p_http int,p_xml text,p_fetch_completed_at timestamptz)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
 if p_status not in ('ok','transport_failed','http_failed','robots_restricted','invalid_feed_content_type') or (p_xml is not null and octet_length(p_xml)>2000000) then raise exception 'Invalid collection result';end if;
 if not exists(select 1 from fx_news_evidence.host_collection_attempts a join fx_news_evidence.edge_sources e using(source_id)
 join fx_news_evidence.source_reviews r using(source_id) join fx_news_evidence.feed_policies p using(endpoint)
 where a.source_id=p_source and a.lease=p_lease and a.finished_at is null and e.lease=p_lease and e.lease_until>=now() and e.approved and p.active and r.commercial_use_approved and r.rights_url=p.rights_url and r.organization=p.organization) then raise exception 'Invalid hosted collector lease';end if;
 result:=public.news_engine_edge_finish_v2(p_source,p_lease,p_status,p_http,p_xml,p_fetch_completed_at);
 update fx_news_evidence.host_collection_attempts set finished_at=now(),last_result=result->>'status' where source_id=p_source and lease=p_lease;
 return result;
end $fn$;
revoke all on function public.news_host_collection_claim(),public.news_host_collection_finish(uuid,uuid,text,int,text,timestamptz) from public,anon,authenticated;
grant execute on function public.news_host_collection_claim(),public.news_host_collection_finish(uuid,uuid,text,int,text,timestamptz) to service_role;
commit;
