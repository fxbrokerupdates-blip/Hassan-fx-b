-- Candidate deployment prerequisite; execute before 001–110 on the isolated
-- restored production copy. Do not execute in live production before recovery
-- acceptance and cutover authorization. No worker activation or network calls.
begin;
do $gate$
declare installed_schema text; installed_version text;
begin
 select n.nspname,e.extversion into installed_schema,installed_version
 from pg_extension e join pg_namespace n on n.oid=e.extnamespace
 where e.extname='http';
 if found and (installed_schema is distinct from 'fx_calendar_transport' or installed_version is distinct from '1.6') then
  raise exception 'Existing HTTP extension is in an unexpected schema or version; do not relocate or replace automatically';
 end if;
 if not found and not exists(select 1 from pg_available_extension_versions where name='http' and version='1.6') then
  raise exception 'Required HTTP extension version 1.6 unavailable';
 end if;
end $gate$;
create schema if not exists fx_calendar_transport;
revoke all on schema fx_calendar_transport from public,anon,authenticated,service_role;
create extension if not exists http with schema fx_calendar_transport version '1.6';
do $verify$
begin
 if not exists(select 1 from pg_extension e join pg_namespace n on n.oid=e.extnamespace where e.extname='http' and e.extversion='1.6' and n.nspname='fx_calendar_transport') then
  raise exception 'Required private transport extension missing';
 end if;
 if has_schema_privilege('anon','fx_calendar_transport','USAGE') or has_schema_privilege('authenticated','fx_calendar_transport','USAGE') or has_schema_privilege('service_role','fx_calendar_transport','USAGE') then
  raise exception 'Private transport schema exposed to API role';
 end if;
 if to_regprocedure('fx_calendar_transport.http_get(character varying)') is null then
  -- Supabase may expose an overload with a different argument type; require
  -- the actual extension-owned callable name rather than inventing a signature.
  if not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='fx_calendar_transport' and p.proname='http_get') then
   raise exception 'Required HTTP GET function missing';
  end if;
 end if;
 if not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='fx_calendar_transport' and p.proname='http_post') then
  raise exception 'Required HTTP POST function missing';
 end if;
end $verify$;
commit;
