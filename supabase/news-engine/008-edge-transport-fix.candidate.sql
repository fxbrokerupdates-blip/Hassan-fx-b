-- Correct the transport JSON encoding; enforce no overlapping publisher host requests.
create or replace function fx_news_evidence.invoke_edge_collector()
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare c fx_news_evidence.edge_config%rowtype;r record;
begin
if not pg_try_advisory_xact_lock(788640232) then return '{"status":"busy"}';end if;
select * into c from fx_news_evidence.edge_config where singleton and enabled;
if not found or c.invoke_url is null then return '{"status":"paused"}';end if;
if not exists(select 1 from fx_news_evidence.edge_sources where approved and next_due<=now() and (lease_until is null or lease_until<now())) then return '{"status":"not_due"}';end if;
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','25000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into r from fx_calendar_transport.http_post(c.invoke_url,jsonb_build_object('token',c.token)::text,'application/json');
perform fx_calendar_transport.http_reset_curlopt();
return jsonb_build_object('http_status',r.status);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();
return '{"status":"transport_failed"}'::jsonb;
end $fn$;
revoke all on function fx_news_evidence.invoke_edge_collector() from public,anon,authenticated,service_role;
create or replace function public.news_engine_edge_claim(p_token text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
if p_token is null or length(p_token)<>64 or not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled and token=p_token) then raise exception 'Not authorized' using errcode='42501';end if;
if not pg_try_advisory_xact_lock(788640231) then return '[]'::jsonb;end if;
with due as (select distinct on(e.host) e.source_id,e.next_due from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r on r.source_id=e.source_id where e.approved and r.commercial_use_approved and e.next_due<=now() and (e.lease_until is null or e.lease_until<now()) and not exists(select 1 from fx_news_evidence.edge_sources busy where busy.host=e.host and busy.lease_until>=now()) order by e.host,e.next_due,e.source_id),
chosen as (select source_id from due order by next_due limit 3),
claimed as (update fx_news_evidence.edge_sources e set lease=gen_random_uuid(),lease_until=now()+interval '2 minutes' from chosen c where e.source_id=c.source_id returning e.source_id,e.endpoint,e.lease)
select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into result from claimed;
return result;
end $fn$;
revoke all on function public.news_engine_edge_claim(text) from public,anon,authenticated;
grant execute on function public.news_engine_edge_claim(text) to service_role;
