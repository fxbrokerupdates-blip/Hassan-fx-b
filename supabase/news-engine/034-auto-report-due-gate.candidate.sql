CREATE OR REPLACE FUNCTION fx_news_evidence.invoke_edge_collector()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare c fx_news_evidence.edge_config%rowtype;r record;
begin
if not pg_try_advisory_xact_lock(788640232) then return '{"status":"busy"}';end if;
select * into c from fx_news_evidence.edge_config where singleton and enabled;
if not found or c.invoke_url is null then return '{"status":"paused"}';end if;
if not exists(select 1 from fx_news_evidence.edge_sources where approved and next_due<=now() and (lease_until is null or lease_until<now())) and not exists(select 1 from public.news_articles a join fx_news_evidence.source_reviews sr on sr.source_id=a.source_id left join fx_news_evidence.auto_reporting_attempts t on t.article_id=a.id where a.status='pending_review' and not a.is_sample and a.original_published_at between now()-interval '14 days' and now() and sr.organization='Securities and Exchange Commission' and sr.commercial_use_approved and sr.verification_status='verified' and (a.title='SEC Seeks Candidates for Membership on the Investor Advisory Committee' or a.title='SEC Publishes Staff Report on Capital-Raising Dynamics' or a.title~'^SEC Appoints [A-Za-z .-]{3,80} to Second Term on PCAOB$') and (t.article_id is null or t.state='claimed' and t.lease_until<now()) and not exists(select 1 from fx_news_evidence.approved_reporting x where x.article_id=a.id)) then return '{"status":"not_due"}';end if;
perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','45000');
perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','4000');
select * into r from fx_calendar_transport.http_post(c.invoke_url,jsonb_build_object('token',c.token)::text,'application/json');
perform fx_calendar_transport.http_reset_curlopt();
return jsonb_build_object('http_status',r.status);
exception when others then
perform fx_calendar_transport.http_reset_curlopt();
return jsonb_build_object('status','transport_failed','sqlstate',SQLSTATE);
end $function$
;
revoke all on function fx_news_evidence.invoke_edge_collector() from public,anon,authenticated,service_role;
