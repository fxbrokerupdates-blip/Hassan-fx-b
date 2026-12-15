-- Assignment 001-C: session-local integration adapter. No invocation in this file.
-- Detailed facts stay in attributed JSON: production has no profile_facts column.
-- Source references only; no broker row edits. Promotion imports are draft-only.
CREATE OR REPLACE FUNCTION pg_temp.fx001c_import(
  p_schema text, p_payload jsonb, p_as_of timestamptz,
  p_release_authorized boolean DEFAULT false
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER AS $func$
DECLARE
  allowed constant text[] := ARRAY['admirals','avatrade','axi','blackbull','cmc-markets','eightcap','etoro','exness','fbs','forex-com','fp-markets','fusion-markets','fxcm','fxpro','fxtm','go-markets','hfm','ic-markets','ig','interactive-brokers','justmarkets','oanda','pepperstone','plus500','saxo','swissquote','tickmill','vantage','xm','xtb'];
  b record; existing record; r jsonb; k text; keys text[] := ARRAY[]::text[];
  sid uuid; bid uuid; src_n integer := 0; promo_n integer := 0; skip_n integer := 0;
  checked timestamptz; starts timestamptz; ends timestamptz; affected integer;
BEGIN
  IF p_schema NOT IN ('pg_temp','public') OR (p_schema='public' AND p_release_authorized IS DISTINCT FROM true) THEN
    RAISE EXCEPTION 'release authorization required';
  END IF;
  IF p_as_of IS NULL OR jsonb_typeof(p_payload) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid payload'; END IF;
  FOR r IN SELECT value FROM jsonb_array_elements(p_payload) ORDER BY value->>'slug', value->>'kind', value->>'source_url', value->>'title' LOOP
    IF NOT coalesce((r->>'slug')=ANY(allowed),false) THEN RAISE EXCEPTION 'broker outside exact scope'; END IF;
    IF r->>'approved_for_application' IS DISTINCT FROM 'true' OR nullif(btrim(r->>'approval_reference'),'') IS NULL
       OR nullif(btrim(r->>'entity'),'') IS NULL OR r->>'entity'='Not established' OR nullif(btrim(r->>'jurisdiction'),'') IS NULL
       OR r->>'jurisdiction'='Not established' OR NOT coalesce((r->>'source_url') ~ '^https://[^/ ]+',false)
       OR NOT coalesce((r->>'checked_at') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$',false) THEN
      RAISE EXCEPTION 'approval, scope, source or exact timestamp missing';
    END IF;
    checked := (r->>'checked_at')::timestamptz;
    IF checked > p_as_of THEN RAISE EXCEPTION 'future evidence timestamp'; END IF;
    EXECUTE format('SELECT id, status, updated_at FROM %I.brokers WHERE slug=$1 FOR UPDATE',p_schema) INTO b USING r->>'slug';
    IF b.id IS NULL OR b.status IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'broker missing or archived'; END IF;
    IF b.updated_at IS DISTINCT FROM (r->>'expected_updated_at')::timestamptz THEN RAISE EXCEPTION 'stale broker snapshot'; END IF;
    bid := b.id;
    IF r->>'kind'='source' THEN
      IF NOT coalesce((r->>'source_kind') IN ('broker_disclosure','regulator_register'),false) OR nullif(btrim(r->>'label'),'') IS NULL THEN RAISE EXCEPTION 'invalid attribution'; END IF;
      k := 'source|'||bid||'|'||(r->>'source_url');
      IF k=ANY(keys) THEN RAISE EXCEPTION 'duplicate payload key'; END IF; keys := array_append(keys,k);
      EXECUTE format('INSERT INTO %I.broker_profile_sources (broker_id,label,url,source_kind,checked_at) VALUES ($1,$2,$3,$4,$5) ON CONFLICT (broker_id,url) DO NOTHING',p_schema)
        USING bid,r->>'label',r->>'source_url',r->>'source_kind',checked;
      GET DIAGNOSTICS affected = ROW_COUNT;
      IF affected=0 THEN
        EXECUTE format('SELECT source_kind FROM %I.broker_profile_sources WHERE broker_id=$1 AND url=$2',p_schema) INTO existing USING bid,r->>'source_url';
        IF existing.source_kind IS DISTINCT FROM r->>'source_kind' THEN RAISE EXCEPTION 'existing source classification conflict'; END IF;
        skip_n := skip_n+1;
      ELSE src_n := src_n+1; END IF;
    ELSIF r->>'kind'='promotion' THEN
      IF r->>'status' IS DISTINCT FROM 'draft' OR r->>'eligibility_verified' IS DISTINCT FROM 'true'
       OR nullif(btrim(r->>'title'),'') IS NULL OR nullif(btrim(r->>'description'),'') IS NULL
       OR nullif(btrim(r->>'withdrawal_conditions'),'') IS NULL OR NOT coalesce((r->>'terms_url') ~ '^https://[^/ ]+',false)
       OR jsonb_typeof(r->'approved_countries') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'promotion publication/eligibility gate'; END IF;
      IF jsonb_array_length(r->'approved_countries')=0 OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(r->'approved_countries') c WHERE c !~ '^[A-Z]{2}$') THEN RAISE EXCEPTION 'invalid country eligibility'; END IF;
      starts := (r->>'starts_at')::timestamptz; ends := (r->>'ends_at')::timestamptz;
      IF starts IS NULL OR ends IS NULL OR starts>p_as_of OR ends<=p_as_of OR ends<=starts THEN RAISE EXCEPTION 'invalid campaign window'; END IF;
      k := 'promotion|'||bid||'|'||(r->>'terms_url')||'|'||(r->>'title');
      IF k=ANY(keys) THEN RAISE EXCEPTION 'duplicate payload key'; END IF; keys := array_append(keys,k);
      sid := md5(k)::uuid;
      -- The natural key is not unique in production. Detect legacy duplicate by exact title/terms or source.
      EXECUTE format('SELECT id FROM %I.broker_promotions WHERE broker_id=$1 AND title=$2 AND (terms_url=$3 OR source_url=$4) AND id<>$5 LIMIT 1',p_schema)
       INTO existing USING bid,r->>'title',r->>'terms_url',r->>'source_url',sid;
      IF existing.id IS NOT NULL THEN RAISE EXCEPTION 'legacy promotion duplicate'; END IF;
      EXECUTE format('INSERT INTO %I.broker_promotions (id,broker_id,title,description,terms_url,source_url,starts_at,ends_at,is_verified,status) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,true,''draft'') ON CONFLICT (id) DO NOTHING',p_schema)
       USING sid,bid,r->>'title',r->>'description',r->>'terms_url',r->>'source_url',starts,ends;
      GET DIAGNOSTICS affected = ROW_COUNT;
      IF affected=0 THEN
        EXECUTE format('SELECT broker_id,title,description,terms_url,source_url,starts_at,ends_at,is_verified,status FROM %I.broker_promotions WHERE id=$1',p_schema) INTO existing USING sid;
        IF existing.broker_id IS DISTINCT FROM bid OR existing.title IS DISTINCT FROM r->>'title'
          OR existing.description IS DISTINCT FROM r->>'description' OR existing.terms_url IS DISTINCT FROM r->>'terms_url'
          OR existing.source_url IS DISTINCT FROM r->>'source_url' OR existing.starts_at IS DISTINCT FROM starts OR existing.ends_at IS DISTINCT FROM ends
          OR existing.is_verified IS DISTINCT FROM true OR existing.status IS DISTINCT FROM 'draft' THEN RAISE EXCEPTION 'promotion changed; no overwrite'; END IF;
        skip_n := skip_n+1;
      ELSE promo_n := promo_n+1; END IF;
    ELSE RAISE EXCEPTION 'unsupported operation; detailed facts remain external';
    END IF;
  END LOOP;
  RETURN jsonb_build_object('source_inserts',src_n,'draft_promotion_inserts',promo_n,'unchanged',skip_n);
END $func$;
