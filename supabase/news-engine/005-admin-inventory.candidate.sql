-- Admin-only organization inventory access. No source activation or untrusted network calls.
grant usage on schema fx_news_evidence to authenticated;
grant select,insert on fx_news_evidence.organizations to authenticated;
create policy news_organizations_admin_read on fx_news_evidence.organizations for select to authenticated using ((select auth.uid()) is not null and ((select public.has_permission('sources.manage')) or (select public.has_permission('health.view'))));
create policy news_organizations_admin_insert on fx_news_evidence.organizations for insert to authenticated with check ((select auth.uid()) is not null and (select public.has_permission('sources.manage')) and not discovery_permitted and rights_status='pending' and last_probe_at is null);
grant execute on function fx_news_evidence.import_organizations(jsonb) to authenticated;
create or replace function public.news_engine_bulk_import(p_rows jsonb)
returns integer language plpgsql security invoker set search_path=pg_catalog as $fn$
begin
if auth.uid() is null or not coalesce(public.has_permission('sources.manage'),false) then raise exception 'Permission denied' using errcode='42501';end if;
return fx_news_evidence.import_organizations(p_rows);
end $fn$;
create or replace function public.news_engine_inventory()
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare result jsonb;
begin
if auth.uid() is null or not (coalesce(public.has_permission('sources.manage'),false) or coalesce(public.has_permission('health.view'),false)) then raise exception 'Permission denied' using errcode='42501';end if;
select jsonb_build_object('total',count(*),'permitted',count(*) filter(where discovery_permitted),'by_category',coalesce((select jsonb_object_agg(category,n) from (select category,count(*) n from fx_news_evidence.organizations group by category) c),'{}'::jsonb)) into result from fx_news_evidence.organizations;
return result;
end $fn$;
revoke all on function public.news_engine_bulk_import(jsonb),public.news_engine_inventory() from public,anon,authenticated;
grant execute on function public.news_engine_bulk_import(jsonb),public.news_engine_inventory() to authenticated;
