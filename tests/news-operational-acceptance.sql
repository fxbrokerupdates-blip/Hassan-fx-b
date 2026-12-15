begin;
-- Read-only operational acceptance against genuine collected records.
do $accept$
declare n int;
begin
 select count(*) into n from public.news_live_headlines where visible;
 if n<9 then raise exception 'Expected independently collected rapid headlines absent';end if;
 if exists(select 1 from public.news_live_headlines group by original_url having count(*)>1) then raise exception 'Duplicate rapid source URL';end if;
 if exists(select 1 from public.news_live_headlines h where h.visible and not exists(
  select 1 from fx_news_evidence.edge_sources e join fx_news_evidence.rapid_source_policies p using(endpoint)
  join fx_news_evidence.source_reviews r using(source_id)
  where e.source_id=h.source_id and e.approved and p.enabled and r.commercial_use_approved and r.organization=p.organization and r.rights_url=p.rights_url
  and h.original_url~p.article_pattern and h.title~*p.title_pattern
  and h.source_name=p.attribution||case when p.currency='AUD' then ' '||extract(year from h.original_published_at)::int::text else '' end
 )) then raise exception 'Visible headline missing exact source and rights policy';end if;
 if exists(select 1 from public.news_live_headlines where visible and (original_published_at>received_at or received_at>evidence_checked_at or evidence_checked_at>published_at or evidence_sha256!~'^[a-f0-9]{64}$')) then raise exception 'Invalid headline evidence timestamps/hash';end if;
 if exists(select 1 from public.news_live_headlines where source_fetch_completed_at is not null and (source_fetch_completed_at<original_published_at or source_fetch_completed_at>received_at)) then raise exception 'Invalid measured fetch completion';end if;
 if exists(select 1 from fx_news_evidence.rapid_collection_runs where inserted_headlines>eligible_items or eligible_items>valid_items) then raise exception 'Invalid rapid run counters';end if;
 if (select count(*) from fx_news_evidence.approved_reporting r join public.news_articles a on a.id=r.article_id where r.approval_policy='sec_rule_proposal_v1' and r.published_at is not null and a.status='published' and a.content_origin='original' and r.evidence_hash~'^[a-f0-9]{64}$' and a.noindex) < 3 then raise exception 'Verified SEC proposal reports missing';end if;
 if has_function_privilege('anon','public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)','execute') or has_function_privilege('anon','public.news_probe_scheduled_claim()','execute') or has_column_privilege('anon','fx_news_evidence.edge_config','token','select') then raise exception 'Private collector or token exposed';end if;
end $accept$;
set local role anon;
select count(id) anonymous_visible_headlines,count(distinct original_url) unique_public_urls from public.news_live_headlines;
reset role;
rollback;