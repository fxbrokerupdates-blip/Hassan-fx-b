-- Optional candidate for isolated compatibility testing only; no automatic deployment.
begin;
do $check$
begin
 if not exists(select 1 from pg_extension e join pg_namespace n on n.oid=e.extnamespace
               where e.extname='pg_trgm' and e.extrelocatable and n.nspname in ('public','extensions')) then
  raise exception 'Unexpected pg_trgm installation';
 end if;
 if not exists(select 1 from pg_namespace where nspname='extensions') then
  raise exception 'Existing trusted extensions schema required';
 end if;
 if has_schema_privilege('anon','extensions','CREATE') or has_schema_privilege('authenticated','extensions','CREATE') then
  raise exception 'Untrusted extension schema';
 end if;
 if exists(select 1 from pg_extension e join pg_namespace n on n.oid=e.extnamespace where e.extname='pg_trgm' and n.nspname='public') then
  alter extension pg_trgm set schema extensions;
 end if;
end $check$;
-- pg_net is non-relocatable: do not drop/recreate or relocate it here.
commit;
