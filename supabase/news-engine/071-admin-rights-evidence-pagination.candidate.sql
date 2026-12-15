begin;
-- Existing invoker/RLS model; grant only non-secret evidence columns.
drop policy if exists news_rights_assessment_admin on fx_news_evidence.rights_assessments;
create policy news_rights_assessment_admin on fx_news_evidence.rights_assessments for select to authenticated using ((select auth.uid()) is not null and ((select public.has_permission('sources.manage')) or (select public.has_permission('health.view'))));
drop policy if exists news_rights_manifest_admin on fx_news_evidence.rights_manifest;
create policy news_rights_manifest_admin on fx_news_evidence.rights_manifest for select to authenticated using ((select auth.uid()) is not null and ((select public.has_permission('sources.manage')) or (select public.has_permission('health.view'))));
drop policy if exists news_rights_pages_admin on fx_news_evidence.rights_policy_pages;
create policy news_rights_pages_admin on fx_news_evidence.rights_policy_pages for select to authenticated using ((select auth.uid()) is not null and ((select public.has_permission('sources.manage')) or (select public.has_permission('health.view'))));
grant select(domain,state,policy_urls,endpoint_count,manifest_count,assessed_at) on fx_news_evidence.rights_assessments to authenticated;
grant select(domain,endpoint,publisher,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,reviewed_at) on fx_news_evidence.rights_manifest to authenticated;
grant select(domain,policy_url,state,attempts,next_due,checked_at,http_status,robots_status,evidence_sha256) on fx_news_evidence.rights_policy_pages to authenticated;
create or replace function public.news_engine_rights_page(p_offset integer default 0,p_limit integer default 25,p_state text default '',p_query text default '')
returns jsonb language plpgsql set search_path to 'pg_catalog'
as $fn$
declare n integer; result jsonb; off integer:=greatest(0,least(1000000,coalesce(p_offset,0))); lim integer:=greatest(1,least(50,coalesce(p_limit,25))); term text:=left(trim(coalesce(p_query,'')),80); st text:=left(coalesce(p_state,''),50);
begin
 if auth.uid() is null or not (coalesce(public.has_permission('sources.manage'),false) or coalesce(public.has_permission('health.view'),false)) then raise exception 'Permission denied' using errcode='42501';end if;
 select count(domain) into n from fx_news_evidence.rights_assessments where (st='' or state=st) and (term='' or domain ilike '%'||term||'%');
 select coalesce(jsonb_agg(jsonb_build_object('domain',a.domain,'state',a.state,'assessed_at',a.assessed_at,'endpoint_count',a.endpoint_count,'manifest_count',a.manifest_count,'policies',a.policy_urls,'manifests',coalesce((select jsonb_agg(to_jsonb(m)) from (select endpoint,publisher,policy_url,license_id,decision,commercial_scope,access_restrictions,attribution,exclusions,publication_format,reviewed_at from fx_news_evidence.rights_manifest m where m.domain=a.domain order by reviewed_at desc,endpoint limit 15)m),'[]'::jsonb),'evidence_pages',coalesce((select jsonb_agg(to_jsonb(p)) from (select policy_url,state,attempts,next_due,checked_at,http_status,robots_status,evidence_sha256 from fx_news_evidence.rights_policy_pages p where p.domain=a.domain order by checked_at desc nulls last,policy_url limit 15)p),'[]'::jsonb)) order by a.domain),'[]'::jsonb) into result from (select domain,state,assessed_at,endpoint_count,manifest_count,policy_urls from fx_news_evidence.rights_assessments where (st='' or state=st) and (term='' or domain ilike '%'||term||'%') order by domain offset off limit lim)a;
 return jsonb_build_object('total',n,'offset',off,'limit',lim,'rows',result);
end $fn$;
revoke all on function public.news_engine_rights_page(integer,integer,text,text) from public,anon;
grant execute on function public.news_engine_rights_page(integer,integer,text,text) to authenticated;
commit;