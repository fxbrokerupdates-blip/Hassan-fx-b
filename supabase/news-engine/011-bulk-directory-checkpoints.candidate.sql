-- V2 bulk directory staging. Isolated development database only.
-- Directory entries never authorize network crawling, collection, or publication.
begin;
create table if not exists fx_news_evidence.directory_batches(
 batch_key text primary key, directory_name text not null, source_url text not null,
 fetched_count integer not null check(fetched_count between 0 and 250),
 accepted_count integer not null check(accepted_count between 0 and 250),
 new_domains integer not null check(new_domains between 0 and 250),
 completed_at timestamptz not null default now()
);
create table if not exists fx_news_evidence.directory_identities(
 directory_name text not null, external_id text not null, organization text not null,
 website_url text not null, domain text not null references fx_news_evidence.organizations(domain),
 source_url text not null, batch_key text not null references fx_news_evidence.directory_batches(batch_key),
 discovered_at timestamptz not null default now(), primary key(directory_name,external_id)
);
alter table fx_news_evidence.directory_batches enable row level security;
alter table fx_news_evidence.directory_identities enable row level security;
revoke all on fx_news_evidence.directory_batches,fx_news_evidence.directory_identities from public,anon,authenticated,service_role;
create or replace function fx_news_evidence.import_directory_batch(p_key text,p_directory text,p_url text,p_rows jsonb)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare n integer; a integer; b integer; result jsonb;
begin
 if p_directory not in ('fdic','wikidata') or p_key is null or length(p_key)>120 or
 (p_directory='fdic' and p_url not like 'https://api.fdic.gov/banks/institutions?%') or
 (p_directory='wikidata' and p_url not like 'https://query.wikidata.org/sparql?%') or
 jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows)>250
 then raise exception 'Invalid directory batch';end if;
 perform pg_advisory_xact_lock(820005001);
 select to_jsonb(t) into result from fx_news_evidence.directory_batches t where batch_key=p_key;
 if found then return result||jsonb_build_object('replayed',true);end if;
 create temporary table if not exists news_directory_stage(external_id text primary key,organization text,website_url text,category text,country text,domain text) on commit drop;
 truncate pg_temp.news_directory_stage;
 insert into pg_temp.news_directory_stage
 select distinct on(external_id) external_id,left(btrim(organization),200),website_url,category,left(country,80),lower(regexp_replace(substring(website_url from '^https://([A-Za-z0-9.-]+)(?:/|[?]|$)'),'^www\.',''))
 from jsonb_to_recordset(p_rows) as x(external_id text,organization text,website_url text,category text,country text)
 where external_id~'^[A-Za-z0-9_-]{1,40}$' and length(btrim(organization)) between 1 and 200 and length(website_url)<=2048
 and website_url~'^https://[A-Za-z0-9.-]+\.[A-Za-z]{2,}(/[^[:space:]]*)?$'
 and website_url!~'[[:cntrl:]@\\]' and category in ('institution','publisher','central_bank','regulator','exchange','government','broker')
 order by external_id,website_url;
 delete from pg_temp.news_directory_stage where domain is null or domain~'\.(local|internal|localhost|test|invalid|example)$' or domain in ('facebook.com','twitter.com','x.com','linkedin.com','wikipedia.org','wikidata.org','example.com','youtube.com','google.com','instagram.com');
 select count(*) into a from pg_temp.news_directory_stage;
 insert into fx_news_evidence.organizations(domain,organization,website_url,category,country,directory_url)
 select distinct on(domain) domain,organization,website_url,category,country,p_url from pg_temp.news_directory_stage order by domain,external_id
 on conflict(domain) do nothing;
 get diagnostics n=row_count;
 insert into fx_news_evidence.directory_batches(batch_key,directory_name,source_url,fetched_count,accepted_count,new_domains)
 values(p_key,p_directory,p_url,jsonb_array_length(p_rows),a,n);
 insert into fx_news_evidence.directory_identities(directory_name,external_id,organization,website_url,domain,source_url,batch_key)
 select p_directory,external_id,organization,website_url,domain,p_url,p_key from pg_temp.news_directory_stage
 on conflict(directory_name,external_id) do nothing;
 get diagnostics b=row_count;
 return jsonb_build_object('batch',p_key,'fetched',jsonb_array_length(p_rows),'accepted',a,'new_domains',n,'new_identities',b,'replayed',false);
end $fn$;
revoke all on function fx_news_evidence.import_directory_batch(text,text,text,jsonb) from public,anon,authenticated,service_role;
commit;