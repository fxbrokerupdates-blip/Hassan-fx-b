-- Review-only validated extension to existing settings keys. No new configuration.
begin;
create or replace function fx_admin_private.validate_site_setting(p_key text,p_value jsonb)
returns boolean language plpgsql immutable set search_path=pg_catalog as $fn$
declare schema jsonb; k text; v jsonb; rule jsonb; n numeric;
begin
 if p_key is null or jsonb_typeof(p_value) is distinct from 'object' then return false;end if;
 schema:=case p_key
 when 'site.general' then '{"name":[2,80],"tagline":[0,120],"domain":[1,120],"contact_email":[3,254],"logo_url":[0,500],"default_language":[1,10],"default_timezone":[1,60]}'::jsonb
 when 'site.seo' then '{"default_title":[0,120],"default_description":[0,300],"og_image":[0,500],"twitter_handle":[0,40]}'::jsonb
 when 'site.footer' then '{"description":[0,400],"newsletter_title":[0,80],"newsletter_text":[0,200],"advertise_title":[0,60],"advertise_text":[0,120],"risk_disclaimer":[0,800],"copyright_name":[0,80]}'::jsonb
 when 'site.legal' then '{"about":[0,20000],"privacy":[0,50000],"terms":[0,50000],"disclaimer":[0,20000],"advertise":[0,5000]}'::jsonb
 when 'site.theme' then '{"light_bg":"hex","dark_navy":"hex","deep_navy":"hex","muted_text":"hex","royal_navy":"hex","bright_gold":"hex","primary_gold":"hex","secondary_navy":"hex"}'::jsonb
 when 'content.access' then '{"guest_preview":"bool"}'::jsonb
 else null end;
 if schema is null or (select count(*) from jsonb_object_keys(schema))<>(select count(*) from jsonb_object_keys(p_value)) then return false;end if;
 for k,rule in select key,value from jsonb_each(schema) loop
  v:=p_value->k;
  if v is null then return false;end if;
  if jsonb_typeof(rule)='array' then
   if jsonb_typeof(v)<>'string' or length(v#>>'{}') not between (rule->>0)::int and (rule->>1)::int then return false;end if;
  elsif rule='"hex"'::jsonb then
   if jsonb_typeof(v)<>'string' or v#>>'{}' !~ '^#[a-fA-F0-9]{6}$' then return false;end if;
  elsif rule='"bool"'::jsonb then
   if jsonb_typeof(v)<>'boolean' then return false;end if;
  else return false;end if;
 end loop;
 if p_key='site.general' then
  if p_value->>'contact_email' !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or p_value->>'domain' !~ '^(https://)?[A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9]$' or p_value->>'default_language' !~ '^[a-z]{2,3}(-[A-Za-z0-9]{2,4})?$' then return false;end if;
  if not exists(select 1 from pg_timezone_names where name=p_value->>'default_timezone') then return false;end if;
 end if;
 if p_key in ('site.general','site.seo') then
  k:=case when p_key='site.general' then 'logo_url' else 'og_image' end;
  if p_value->>k<>'' and p_value->>k !~ '^(https://[A-Za-z0-9][A-Za-z0-9.-]*([/?#][^[:space:]<>]*)?|/?images/[A-Za-z0-9._/-]+)$' then return false;end if;
 end if;
 return true;
end $fn$;
-- timezone catalog is stable, not immutable.
alter function fx_admin_private.validate_site_setting(text,jsonb) stable;
revoke all on function fx_admin_private.validate_site_setting(text,jsonb) from public,anon,authenticated,service_role;
do $patch$
declare d text;
begin
 d:=pg_get_functiondef('public.fx_admin_module_rows(text)'::regprocedure);
 if strpos(d,'(''site.general'',''site.maintenance'',''site.registration'')')=0 then raise exception 'Unexpected setting projection';end if;
 execute replace(d,'(''site.general'',''site.maintenance'',''site.registration'')','(''site.general'',''site.maintenance'',''site.registration'',''site.theme'',''site.seo'',''site.footer'',''site.legal'',''content.access'')');
 d:=pg_get_functiondef('public.fx_admin_module_update(text,text,jsonb)'::regprocedure);
 if strpos(d,'else raise exception ''Use existing validated server settings editor for this key'' using errcode=''42501'';end if;')=0 then raise exception 'Unexpected setting writer';end if;
 -- Preserve exact existing maintenance and registration schemas.
 d:=replace(d,'else raise exception ''Use existing validated server settings editor for this key'' using errcode=''42501'';end if;',
 'elsif not fx_admin_private.validate_site_setting(p_id,setting) then raise exception ''Unknown setting or invalid value'' using errcode=''22023'';end if;');
 d:=replace(d,'octet_length(p_values::text)>24000','octet_length(p_values::text)>180000 or (p_module<>''settings'' and octet_length(p_values::text)>24000)');
 execute d;
end $patch$;
commit;
