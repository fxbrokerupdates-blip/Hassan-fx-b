-- Reviewable additive candidate. Apply only to authorized isolated development.
-- Public evidence only; reject unknown/private keys even through direct REST writes.
begin;
alter table public.brokers add column if not exists profile_facts jsonb not null default '[]'::jsonb;
create or replace function public.valid_broker_profile_facts(facts jsonb)
returns boolean language plpgsql immutable strict security invoker set search_path=pg_catalog as $$
declare item jsonb; k text; source_host text; fact_date date;
begin
 if jsonb_typeof(facts)<>'array' then return false; end if;
 if jsonb_array_length(facts)>150 then return false; end if;
 for item in select value from jsonb_array_elements(facts) loop
  if jsonb_typeof(item)<>'object' then return false; end if;
  if exists(select 1 from jsonb_object_keys(item) as fields(key) where key not in ('category','field','value','entity','jurisdiction','account','source','checkedOn','status','restrictions')) then return false; end if;
  foreach k in array array['category','field','value','entity','jurisdiction','source','checkedOn','status','restrictions'] loop
   if jsonb_typeof(item->k) is distinct from 'string' or nullif(btrim(item->>k),'') is null or length(item->>k)>(case when k='source' then 2048 else 500 end) then return false; end if;
  end loop;
  if item->>'category' not in ('overview','account','platform','instrument','payment','support','restriction') or item->>'status' not in ('source_disclosure','historical','conflicting','unverified') then return false; end if;
  if item ? 'account' and (jsonb_typeof(item->'account') is distinct from 'string' or nullif(btrim(item->>'account'),'') is null or length(item->>'account')>150) then return false; end if;
  if item->>'category'='account' and (not(item ? 'account') or btrim(item->>'entity')='Not established' or btrim(item->>'jurisdiction')='Not established') then return false; end if;
  if (item->>'source') !~* '^https://[a-z0-9][a-z0-9.-]*\.[a-z]{2,63}([/?#][!-~]*)?$' or (item->>'source') ~ '[[:space:]]' or position(chr(92) in (item->>'source'))>0 then return false; end if;
  source_host=lower(split_part(split_part(split_part(substring(item->>'source' from 9),'/',1),'?',1),'#',1));
  if source_host ~ '(^|\.)(example\.(com|net|org)|invalid|test|localhost|local|internal|onion)$' then return false; end if;
  if (item->>'checkedOn') !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
  begin
   fact_date=make_date(substring(item->>'checkedOn' from 1 for 4)::int,substring(item->>'checkedOn' from 6 for 2)::int,substring(item->>'checkedOn' from 9 for 2)::int);
  exception when others then return false;
  end;
 end loop;
 return true;
end $$;
revoke all on function public.valid_broker_profile_facts(jsonb) from public,anon;
grant execute on function public.valid_broker_profile_facts(jsonb) to authenticated,service_role;
alter table public.brokers add constraint brokers_profile_facts_shape check (public.valid_broker_profile_facts(profile_facts));
commit;
