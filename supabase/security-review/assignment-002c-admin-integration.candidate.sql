-- Review-only isolated candidate; not an automatic migration.
-- Reuse existing roles, permissions, tables and administrative audit records.
begin;
create or replace function public.fx_admin_module_rows(p_module text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $fn$
declare perm text; v_rows jsonb;
begin
 perm:=case p_module when 'brokers' then 'brokers.manage' when 'sources' then 'sources.manage'
 when 'users' then 'users.view' when 'audit' then 'audit.view' when 'settings' then 'settings.manage'
 when 'navigation' then 'homepage.manage' when 'footer' then 'homepage.manage' when 'ads' then 'ads.manage'
 when 'intelligence' then 'health.view' else null end;
 if auth.uid() is null or perm is null or not public.is_staff() or not public.has_permission(perm) then
  raise exception 'Not authorized' using errcode='42501';
 end if;
 case p_module
 when 'brokers' then select coalesce(jsonb_agg(r),'[]') into v_rows from (select id,name,short_description,headquarters,website_url,status,last_verified_at,is_sample from public.brokers order by name limit 200) r;
 when 'sources' then select coalesce(jsonb_agg(r),'[]') into v_rows from (select id,name,enabled,refresh_minutes,collection_permitted,last_success_at,last_error from public.news_sources order by name limit 200) r;
 when 'users' then select coalesce(jsonb_agg(r),'[]') into v_rows from (select id,full_name,case when public.has_permission('users.pii') then email else null end email,status,email_verified_at from public.profiles order by created_at desc limit 100) r;
 when 'audit' then select coalesce(jsonb_agg(r),'[]') into v_rows from (select id,actor_id,case when public.has_permission('users.pii') then actor_email else null end actor_email,action,resource,resource_id,result,created_at from public.admin_audit_logs order by id desc limit 100) r;
 when 'settings' then select coalesce(jsonb_agg(r),'[]') into v_rows from (select key,value from public.website_settings where key in ('site.general','site.maintenance','site.registration') order by key) r;
 when 'navigation' then select coalesce(jsonb_agg(r),'[]') into v_rows from (select id,label,href,sort_order,is_visible,parent_id from public.navigation_items where (not exists(select 1 from public.website_settings where key='site.catalog_version' and value->>'version'='1') or id::text like 'f2002c00-0000-4000-8000-%') order by sort_order limit 200) r;
 when 'footer' then select coalesce(jsonb_agg(r),'[]') into v_rows from (select id,title,items,sort_order,is_visible from public.footer_sections where (not exists(select 1 from public.website_settings where key='site.catalog_version' and value->>'version'='1') or starts_with(column_key,'premium_catalog_')) order by sort_order limit 100) r;
 when 'ads' then select coalesce(jsonb_agg(r),'[]') into v_rows from (select id,campaign_name,advertiser,headline,destination_url,placement,is_active,starts_at,ends_at,impressions,clicks from public.advertisements order by created_at desc limit 100) r;
 when 'intelligence' then
  if to_regclass('public.market_intelligence_health') is null or to_regclass('public.macro_source_health') is null then raise exception 'Collector health schema unavailable'; end if;
  execute 'select coalesce(jsonb_agg(r),''[]'') from (select ''intelligence'' kind,provider,last_attempt,last_success,last_error from public.market_intelligence_health union all select ''macro'',provider,last_attempt,last_success,last_error from public.macro_source_health order by kind,provider limit 200) r' into v_rows;
 end case;
 return v_rows;
end $fn$;
revoke all on function public.fx_admin_module_rows(text) from public,anon,authenticated;
grant execute on function public.fx_admin_module_rows(text) to authenticated;

create or replace function public.fx_admin_module_update(p_module text,p_id text,p_values jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $fn$
declare perm text; allowed text[]; k text; v text; target uuid; changed int; current_status text; current_slug text; approved_at timestamptz; editing_fields boolean; setting jsonb;
begin
 perm:=case p_module when 'brokers' then 'brokers.manage' when 'sources' then 'sources.manage'
 when 'users' then 'users.manage' when 'settings' then 'settings.manage'
 when 'navigation' then 'homepage.manage' when 'footer' then 'homepage.manage' when 'ads' then 'ads.manage' else null end;
 if auth.uid() is null or perm is null or not public.is_staff() or not public.has_permission(perm) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_values is null or jsonb_typeof(p_values)<>'object' or p_values='{}' or octet_length(p_values::text)>24000 then raise exception 'Invalid update' using errcode='22023';end if;
 allowed:=case p_module when 'brokers' then array['name','short_description','headquarters','website_url','status']
 when 'sources' then array['enabled','refresh_minutes'] when 'users' then array['status']
 when 'settings' then array['value'] when 'navigation' then array['label','href','sort_order','is_visible']
 when 'footer' then array['title','items','sort_order','is_visible']
 when 'ads' then array['headline','destination_url','is_active'] end;
 for k in select jsonb_object_keys(p_values) loop
  if not k=any(allowed) then raise exception 'Protected or unknown field: %',k using errcode='42501';end if;
  v:=p_values->>k;
  if k in ('enabled','is_visible','is_active') and jsonb_typeof(p_values->k)<>'boolean' then raise exception 'Boolean required' using errcode='22023';end if;
  if k in ('refresh_minutes','sort_order') and (jsonb_typeof(p_values->k)<>'number' or v !~ '^[0-9]{1,5}$') then raise exception 'Integer required' using errcode='22023';end if;
  if k in ('name','label','title','headline','headquarters','short_description','website_url','href','destination_url','status') and (jsonb_typeof(p_values->k)<>'string' or length(v)>case when k in ('href','website_url','destination_url') then 500 when k='short_description' then 300 else 200 end or v ~ '[[:cntrl:]]') then raise exception 'Invalid text' using errcode='22023';end if;
  if k in ('website_url','destination_url') and v !~ '^https://[^[:space:]<>]+$' then raise exception 'HTTPS URL required' using errcode='22023';end if;
  if k='href' and v !~ '^(https://[^[:space:]<>]+|/([a-zA-Z0-9_./?&=%#-]*))$' then raise exception 'Invalid link' using errcode='22023';end if;
  if k='href' and v like '//%' then raise exception 'Invalid link' using errcode='22023';end if;
  if k in ('name','label','title') and length(btrim(v))<2 then raise exception 'Name required' using errcode='22023';end if;
 end loop;
 if p_module<>'settings' then target:=p_id::uuid;end if;
 case p_module
 when 'brokers' then
  select b.status,b.slug,b.last_verified_at,((p_values?'name' and b.name is distinct from p_values->>'name') or (p_values?'short_description' and b.short_description is distinct from p_values->>'short_description') or (p_values?'headquarters' and b.headquarters is distinct from p_values->>'headquarters') or (p_values?'website_url' and b.website_url is distinct from p_values->>'website_url'))
  into current_status,current_slug,approved_at,editing_fields from public.brokers b where b.id=target for update;
  if p_values ? 'status' and p_values->>'status' not in ('active','archived') then raise exception 'Invalid broker status';end if;
  -- Preserve the original 30-broker release boundary and existing approval timestamp.
  -- This operation cannot create an approval. Editing invalidates a previously reviewed snapshot.
  if editing_fields and approved_at is not null and current_status='active' and coalesce(p_values->>'status','active')<>'archived' then
   raise exception 'Archive the approved profile before changing its reviewed content';
  end if;
  if p_values->>'status'='active' and current_status is distinct from 'active' then
   if editing_fields or approved_at is null or not isfinite(approved_at) or approved_at>now()
      or current_slug not in ('admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb')
   then raise exception 'Activation requires existing editorial release approval';end if;
  end if;
  update public.brokers set name=coalesce(p_values->>'name',name),short_description=coalesce(p_values->>'short_description',short_description),headquarters=coalesce(p_values->>'headquarters',headquarters),website_url=coalesce(p_values->>'website_url',website_url),status=coalesce(p_values->>'status',status),last_verified_at=case when editing_fields then null else last_verified_at end where id=target and not is_sample;
 when 'sources' then
  if p_values ? 'refresh_minutes' and (p_values->>'refresh_minutes')::int not between 2 and 1440 then raise exception 'Refresh interval must be 2–1440';end if;
  update public.news_sources set enabled=coalesce((p_values->>'enabled')::boolean,enabled),refresh_minutes=coalesce((p_values->>'refresh_minutes')::int,refresh_minutes)
  where id=target and (not coalesce((p_values->>'enabled')::boolean,false) or collection_permitted) and not auto_publish;
 when 'users' then
  if target=auth.uid() or p_values->>'status' not in ('active','suspended') then raise exception 'Invalid status change' using errcode='42501';end if;
  if exists(select 1 from public.user_roles where user_id=target and role_key in ('administrator','super_admin')) then raise exception 'Protected staff account; use existing Super Admin server workflow' using errcode='42501';end if;
  update public.profiles set status=p_values->>'status',suspended_reason=case when p_values->>'status'='suspended' then 'Administrative suspension' else null end where id=target and status in ('active','suspended');
 when 'settings' then
  setting:=p_values->'value';
  if jsonb_typeof(setting)<>'object' then raise exception 'Object required';end if;
  -- Existing Next.js settings schemas: only non-secret settings with exact field contracts.
  if p_id='site.maintenance' then
   if (select count(*) from jsonb_object_keys(setting))<>2 or jsonb_typeof(setting->'enabled') is distinct from 'boolean' or jsonb_typeof(setting->'message') is distinct from 'string' or length(setting->>'message')>500 then raise exception 'Invalid maintenance setting';end if;
  elsif p_id='site.registration' then
   if (select count(*) from jsonb_object_keys(setting))<>3 or jsonb_typeof(setting->'enabled') is distinct from 'boolean' or jsonb_typeof(setting->'require_email_verification') is distinct from 'boolean' or jsonb_typeof(setting->'terms_version') is distinct from 'string' or length(setting->>'terms_version')>20 then raise exception 'Invalid registration setting';end if;
  else raise exception 'Use existing validated server settings editor for this key' using errcode='42501';end if;
  update public.website_settings set value=setting,updated_by=auth.uid() where key=p_id;
 when 'navigation' then
  if exists(select 1 from public.website_settings where key='site.catalog_version' and value->>'version'='1') and target::text not like 'f2002c00-0000-4000-8000-%' then raise exception 'Legacy navigation record is not part of the active catalog' using errcode='42501';end if;
  update public.navigation_items set label=coalesce(p_values->>'label',label),href=coalesce(p_values->>'href',href),sort_order=coalesce((p_values->>'sort_order')::int,sort_order),is_visible=coalesce((p_values->>'is_visible')::boolean,is_visible) where id=target;
 when 'footer' then
  if exists(select 1 from public.website_settings where key='site.catalog_version' and value->>'version'='1') and not exists(select 1 from public.footer_sections where id=target and starts_with(column_key,'premium_catalog_')) then raise exception 'Legacy footer record is not part of the active catalog' using errcode='42501';end if;
  if p_values ? 'items' then
   if jsonb_typeof(p_values->'items')<>'array' or jsonb_array_length(p_values->'items')>50 then raise exception 'Invalid footer links';end if;
   if exists(select 1 from jsonb_array_elements(p_values->'items') x where jsonb_typeof(x)<>'object' or jsonb_typeof(x->'label') is distinct from 'string' or jsonb_typeof(x->'href') is distinct from 'string' or length(x->>'label')>120 or length(x->>'href')>500 or x->>'href' !~ '^(https://[^[:space:]<>]+|/[a-zA-Z0-9_./?&=%#-]*)$' or x->>'href' like '//%') then raise exception 'Invalid footer link';end if;
  end if;
  update public.footer_sections set title=coalesce(p_values->>'title',title),items=coalesce(p_values->'items',items),sort_order=coalesce((p_values->>'sort_order')::int,sort_order),is_visible=coalesce((p_values->>'is_visible')::boolean,is_visible) where id=target;
 when 'ads' then
  update public.advertisements set headline=coalesce(p_values->>'headline',headline),destination_url=coalesce(p_values->>'destination_url',destination_url),is_active=coalesce((p_values->>'is_active')::boolean,is_active) where id=target;
 end case;
 get diagnostics changed=row_count;
 if changed<>1 then raise exception 'Record not found or protected' using errcode='P0002';end if;
 -- Atomic trusted audit: identity and result derive from the actual successful operation.
 insert into public.admin_audit_logs(actor_id,actor_email,action,resource,resource_id,summary,result)
 values(auth.uid(),(select email from public.profiles where id=auth.uid()),'update',p_module,p_id,jsonb_build_object('changed',(select jsonb_agg(key order by key) from jsonb_object_keys(p_values) key)),'success');
 return jsonb_build_object('ok',true);
end $fn$;
revoke all on function public.fx_admin_module_update(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.fx_admin_module_update(text,text,jsonb) to authenticated;
commit;
