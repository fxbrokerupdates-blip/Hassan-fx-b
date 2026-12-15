-- 001-E: superseding review-only candidate. Apply instead of 001-D, not on top of it.
-- REVIEW ONLY. Do not execute against production or persistent development.
BEGIN;
-- Reviewable additive candidate. Apply only to authorized isolated development.
-- Public evidence only; reject unknown/private keys even through direct REST writes.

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
DO $shape$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.brokers'::regclass AND conname='brokers_profile_facts_shape') THEN ALTER TABLE public.brokers ADD CONSTRAINT brokers_profile_facts_shape CHECK (public.valid_broker_profile_facts(profile_facts)); END IF; END $shape$;


ALTER TABLE public.broker_promotions ADD COLUMN IF NOT EXISTS legal_entity text,
 ADD COLUMN IF NOT EXISTS eligible_regions text,
 ADD COLUMN IF NOT EXISTS public_listing_permitted boolean NOT NULL DEFAULT false,
 ADD COLUMN IF NOT EXISTS checked_at timestamptz,
 ADD COLUMN IF NOT EXISTS eligible_country_codes text[] NOT NULL DEFAULT '{}',
 ADD COLUMN IF NOT EXISTS withdrawal_conditions text;
-- Duplicate legacy rows must be reconciled before deployment; never silently delete.
CREATE UNIQUE INDEX IF NOT EXISTS fx001d_promotion_identity ON public.broker_promotions
 (broker_id,lower(btrim(title)),coalesce(lower(btrim(legal_entity)),''),coalesce(terms_url,''));
CREATE SCHEMA IF NOT EXISTS fx_broker_release;
REVOKE ALL ON SCHEMA fx_broker_release FROM PUBLIC,anon,authenticated;
DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='fx_broker_release_writer') THEN CREATE ROLE fx_broker_release_writer NOLOGIN; END IF; END $$;
DO $roles$ BEGIN
 IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='fx_broker_release_executor') THEN RAISE EXCEPTION 'executor role already exists; inspect before proceeding'; END IF;
 CREATE ROLE fx_broker_release_executor NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
END $roles$;
GRANT USAGE ON SCHEMA fx_broker_release TO fx_broker_release_writer,fx_broker_release_executor;
GRANT USAGE ON SCHEMA public TO fx_broker_release_executor;
-- The executor owns only the function; it is not a table owner and cannot bypass RLS.
-- No login or membership in the executor role is granted.
REVOKE ALL ON public.brokers,public.broker_profile_sources,public.broker_promotions FROM fx_broker_release_writer;
REVOKE UPDATE(profile_facts,updated_at) ON public.brokers FROM fx_broker_release_writer;
-- Fail closed on inherited or PUBLIC write privileges on the operator role.
DO $acl$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['public.brokers','public.broker_profile_sources','public.broker_promotions'] LOOP
 IF has_table_privilege('fx_broker_release_writer',t,'INSERT,UPDATE,DELETE,TRUNCATE,TRIGGER') OR has_any_column_privilege('fx_broker_release_writer',t,'INSERT,UPDATE') THEN RAISE EXCEPTION 'operator has inherited direct write privileges on %',t; END IF;
 END LOOP;
END $acl$;
-- DBA grants trusted membership separately; no caller Boolean authorizes execution.
CREATE OR REPLACE FUNCTION fx_broker_release.import_reviewed(p_slug text,p_expected_version timestamptz,p_items jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $body$
DECLARE b record; r jsonb; v jsonb; k text; keys text[]:='{}'; n int; facts int:=0; sources int:=0; promos int:=0;
BEGIN
 -- EXECUTE ACL is the authorization boundary. current_user is the isolated executor.
 IF current_user <> 'fx_broker_release_executor' THEN RAISE EXCEPTION 'unexpected executor'; END IF;
 IF NOT coalesce(p_slug=ANY(ARRAY['admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb']),false) OR jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'scope/payload'; END IF;
 SELECT id,status,updated_at,profile_facts INTO b FROM public.brokers WHERE slug=p_slug FOR UPDATE;
 IF NOT FOUND OR b.status<>'active' THEN RAISE EXCEPTION 'archived or missing'; END IF;
 IF b.updated_at IS DISTINCT FROM p_expected_version THEN RAISE EXCEPTION 'stale version'; END IF;
 FOR r IN SELECT value FROM jsonb_array_elements(p_items) LOOP
  IF nullif(btrim(r->>'approval_reference'),'') IS NULL OR r->>'approved' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'review gate'; END IF;
  IF r->>'kind'='fact' THEN
   v:=r->'fact';
   IF NOT coalesce(public.valid_broker_profile_facts(jsonb_build_array(v)),false) OR v->>'entity'='Not established' OR v->>'jurisdiction'='Not established' OR v->>'status' IS DISTINCT FROM 'source_disclosure' OR (v->>'checkedOn')::date>current_date THEN RAISE EXCEPTION 'invalid fact'; END IF;
   k:='fact|'||v::text;
   IF k=ANY(keys) THEN RAISE EXCEPTION 'duplicate payload'; END IF; keys:=array_append(keys,k);
   IF NOT b.profile_facts @> jsonb_build_array(v) THEN b.profile_facts:=b.profile_facts||jsonb_build_array(v); facts:=facts+1; END IF;
   -- Date-only publisher review remains date-only; do not invent checked_at.
   IF r ? 'checked_at' THEN
    IF NOT coalesce((r->>'checked_at') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$',false) OR (r->>'checked_at')::timestamptz>now() OR ((r->>'checked_at')::timestamptz AT TIME ZONE 'UTC')::date<>(v->>'checkedOn')::date THEN RAISE EXCEPTION 'invalid source timestamp'; END IF;
    INSERT INTO public.broker_profile_sources(broker_id,label,url,source_kind,checked_at) VALUES(b.id,v->>'field',v->>'source','broker_disclosure',(r->>'checked_at')::timestamptz) ON CONFLICT(broker_id,url) DO NOTHING;
    GET DIAGNOSTICS n=ROW_COUNT; sources:=sources+n;
   END IF;
  ELSIF r->>'kind'='promotion' THEN
   IF r->>'status' IS DISTINCT FROM 'draft' OR r->>'eligibility_verified' IS DISTINCT FROM 'true' OR nullif(btrim(r->>'entity'),'') IS NULL OR nullif(btrim(r->>'title'),'') IS NULL OR nullif(btrim(r->>'withdrawal_conditions'),'') IS NULL OR nullif(btrim(r->>'eligible_regions'),'') IS NULL OR NOT coalesce((r->>'terms_url') ~ '^https://[^/ ]+',false) OR NOT coalesce((r->>'source_url') ~ '^https://[^/ ]+',false) OR jsonb_typeof(r->'countries') IS DISTINCT FROM 'array' OR NOT coalesce((r->>'checked_at') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$',false) THEN RAISE EXCEPTION 'promotion gate'; END IF;
   IF jsonb_array_length(r->'countries')=0 OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(r->'countries') c WHERE c !~ '^[A-Z]{2}$') OR (r->>'checked_at')::timestamptz>now() OR (r->>'starts_at')::timestamptz IS NULL OR (r->>'ends_at')::timestamptz IS NULL OR (r->>'starts_at')::timestamptz>now() OR (r->>'ends_at')::timestamptz<=now() THEN RAISE EXCEPTION 'promotion eligibility/date'; END IF;
   k:='promotion|'||lower(btrim(r->>'title'))||'|'||lower(btrim(r->>'entity'))||'|'||(r->>'terms_url');
   IF k=ANY(keys) THEN RAISE EXCEPTION 'duplicate payload'; END IF; keys:=array_append(keys,k);
   INSERT INTO public.broker_promotions(broker_id,title,description,terms_url,source_url,starts_at,ends_at,is_verified,status,legal_entity,eligible_regions,public_listing_permitted,checked_at,eligible_country_codes,withdrawal_conditions)
   VALUES(b.id,r->>'title',r->>'description',r->>'terms_url',r->>'source_url',(r->>'starts_at')::timestamptz,(r->>'ends_at')::timestamptz,true,'draft',r->>'entity',r->>'eligible_regions',false,(r->>'checked_at')::timestamptz,ARRAY(SELECT DISTINCT value FROM jsonb_array_elements_text(r->'countries') ORDER BY value),r->>'withdrawal_conditions') ON CONFLICT DO NOTHING;
   GET DIAGNOSTICS n=ROW_COUNT; promos:=promos+n;
  ELSE RAISE EXCEPTION 'unsupported kind'; END IF;
 END LOOP;
 IF facts>0 THEN UPDATE public.brokers SET profile_facts=b.profile_facts,updated_at=clock_timestamp() WHERE id=b.id; END IF;
 RETURN jsonb_build_object('facts',facts,'sources',sources,'draft_promotions',promos);
END $body$;
REVOKE ALL ON FUNCTION fx_broker_release.import_reviewed(text,timestamptz,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION fx_broker_release.import_reviewed(text,timestamptz,jsonb) TO fx_broker_release_writer;
ALTER FUNCTION fx_broker_release.import_reviewed(text,timestamptz,jsonb) OWNER TO fx_broker_release_executor;
GRANT EXECUTE ON FUNCTION public.valid_broker_profile_facts(jsonb) TO fx_broker_release_executor;
GRANT SELECT ON public.brokers,public.broker_profile_sources,public.broker_promotions TO fx_broker_release_executor;
GRANT UPDATE(profile_facts,updated_at) ON public.brokers TO fx_broker_release_executor;
GRANT INSERT(broker_id,label,url,source_kind,checked_at) ON public.broker_profile_sources TO fx_broker_release_executor;
GRANT INSERT(broker_id,title,description,terms_url,source_url,starts_at,ends_at,is_verified,status,legal_entity,eligible_regions,public_listing_permitted,checked_at,eligible_country_codes,withdrawal_conditions) ON public.broker_promotions TO fx_broker_release_executor;
CREATE POLICY fx001d_writer_brokers_read ON public.brokers FOR SELECT TO fx_broker_release_executor USING (status='active' AND slug IN ('admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb'));
CREATE POLICY fx001d_writer_brokers_update ON public.brokers FOR UPDATE TO fx_broker_release_executor USING (status='active' AND slug IN ('admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb')) WITH CHECK (status='active' AND slug IN ('admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb'));
CREATE POLICY fx001d_writer_source_insert ON public.broker_profile_sources FOR INSERT TO fx_broker_release_executor WITH CHECK (EXISTS (SELECT 1 FROM public.brokers b WHERE b.id=broker_id AND b.status='active' AND b.slug IN ('admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb')));
CREATE POLICY fx001d_writer_source_read ON public.broker_profile_sources FOR SELECT TO fx_broker_release_executor USING (EXISTS (SELECT 1 FROM public.brokers b WHERE b.id=broker_id AND b.status='active' AND b.slug IN ('admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb')));
CREATE POLICY fx001d_writer_promo_insert ON public.broker_promotions FOR INSERT TO fx_broker_release_executor WITH CHECK (status='draft' AND NOT public_listing_permitted AND EXISTS (SELECT 1 FROM public.brokers b WHERE b.id=broker_id AND b.status='active' AND b.slug IN ('admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb')));
CREATE POLICY fx001d_writer_promo_read ON public.broker_promotions FOR SELECT TO fx_broker_release_executor USING (EXISTS (SELECT 1 FROM public.brokers b WHERE b.id=broker_id AND b.status='active' AND b.slug IN ('admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb')));
-- No trusted regional identity yet: prevent public reads regardless of older permissive policies.
CREATE POLICY fx001d_public_promo_fail_closed ON public.broker_promotions AS RESTRICTIVE FOR SELECT TO anon,authenticated USING (public.has_permission('brokers.manage'));
COMMIT;
