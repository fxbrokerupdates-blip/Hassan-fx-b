-- Candidate organization inventory extends the existing feed evidence registry.
-- A directory entry is discovery evidence only. No feed is guessed or activated.
create table if not exists fx_news_evidence.organizations (
 domain text primary key check(domain ~ '^[a-z0-9][a-z0-9.-]*\.[a-z]{2,}$'),
 organization text not null,
 website_url text not null check(website_url like 'https://%'),
 category text not null check(category in ('broker','central_bank','regulator','exchange','government','publisher','institution')),
 country text,
 directory_url text not null,
 discovered_at timestamptz not null default now(),
 rights_status text not null default 'pending' check(rights_status in ('pending','approved','restricted')),
 discovery_permitted boolean not null default false,
 last_probe_at timestamptz
);
alter table fx_news_evidence.organizations enable row level security;
revoke all on fx_news_evidence.organizations from public,anon,authenticated;
create or replace function fx_news_evidence.import_organizations(p_rows jsonb)
returns integer language plpgsql security invoker set search_path=pg_catalog as $fn$
declare n integer;
begin
if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows)>250 then raise exception 'Expected batch of up to 250 organizations';end if;
insert into fx_news_evidence.organizations(domain,organization,website_url,category,country,directory_url)
select distinct on(domain) domain,left(btrim(organization),200),website_url,category,left(country,80),directory_url
from (
 select lower(regexp_replace(substring(website_url from '^https://([A-Za-z0-9.-]+)(?:/|\?|$)'),'^www\.','')) domain,*
 from jsonb_to_recordset(p_rows) as r(organization text,website_url text,category text,country text,directory_url text)
) x where domain is not null and domain ~ '^[a-z0-9][a-z0-9.-]*\.[a-z]{2,}$' and domain not like '%.local' and domain not like '%.internal' and length(website_url)<=2048 and length(btrim(organization))>0 and directory_url like 'https://%'
order by domain,organization
on conflict(domain) do nothing;
get diagnostics n=row_count;
return n;
end $fn$;
revoke all on function fx_news_evidence.import_organizations(jsonb) from public,anon,authenticated;
