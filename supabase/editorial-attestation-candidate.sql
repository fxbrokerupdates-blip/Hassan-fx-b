-- Candidate for isolated rehearsal. No production authorization.
BEGIN;
CREATE SCHEMA IF NOT EXISTS fx_editorial_private;
REVOKE ALL ON SCHEMA fx_editorial_private FROM PUBLIC,anon,authenticated,service_role;
CREATE TABLE IF NOT EXISTS fx_editorial_private.attestations (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 article_id uuid NOT NULL, reviewer_id uuid NOT NULL,
 reviewed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 reviewed_tx bigint NOT NULL,
 decision text NOT NULL CHECK(decision IN ('published','scheduled','rejected')),
 accuracy_confirmed boolean NOT NULL, rights_confirmed boolean NOT NULL,
 version jsonb NOT NULL, rejection_reason text,
 CHECK ((decision='rejected' AND nullif(btrim(rejection_reason),'') IS NOT NULL) OR
 (decision IN ('published','scheduled') AND accuracy_confirmed AND rights_confirmed))
);
ALTER TABLE fx_editorial_private.attestations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA fx_editorial_private FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA fx_editorial_private FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX IF NOT EXISTS editorial_article_version_idx ON fx_editorial_private.attestations(article_id,id DESC);
CREATE OR REPLACE FUNCTION fx_editorial_private.version(a public.news_articles)
RETURNS jsonb LANGUAGE sql STABLE SET search_path='' SET timezone='UTC' AS $$
 SELECT to_jsonb(a)-ARRAY['id','status','published_at','updated_at','created_at','created_by','updated_by','view_count','search','dedupe_hash','title_fingerprint']::text[]
$$;
REVOKE ALL ON FUNCTION fx_editorial_private.version(public.news_articles) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION fx_editorial_private.guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $$
DECLARE prior fx_editorial_private.attestations%rowtype; unchanged boolean:=false; permitted boolean;
BEGIN
 IF TG_OP='UPDATE' THEN
  IF OLD.source_id IS NOT NULL AND NEW.source_id IS DISTINCT FROM OLD.source_id THEN
   RAISE EXCEPTION 'Collected source identity is immutable' USING ERRCODE='42501';
  END IF;
  unchanged := fx_editorial_private.version(OLD)=fx_editorial_private.version(NEW);
 END IF;
 IF NEW.source_id IS NULL THEN RETURN NEW; END IF;
 -- Preserve existing published content without inventing retrospective review.
 IF TG_OP='UPDATE' AND OLD.status='published' AND NEW.status='published' AND unchanged AND NEW.published_at IS NOT DISTINCT FROM OLD.published_at THEN RETURN NEW; END IF;
 IF NEW.status NOT IN ('published','scheduled','rejected') THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' AND OLD.status=NEW.status AND unchanged AND NEW.status='rejected' THEN RETURN NEW; END IF;
 SELECT * INTO prior FROM fx_editorial_private.attestations a WHERE a.article_id=NEW.id ORDER BY a.id DESC LIMIT 1;
 IF NOT FOUND OR prior.version IS DISTINCT FROM fx_editorial_private.version(NEW) THEN
   RAISE EXCEPTION 'Exact editorial version requires review' USING ERRCODE='42501';
 END IF;
 IF NEW.status='rejected' THEN
  IF prior.decision<>'rejected' OR prior.reviewed_tx<>txid_current() OR prior.reviewer_id IS DISTINCT FROM auth.uid() OR nullif(btrim(NEW.needs_review_reason),'') IS NULL THEN
   RAISE EXCEPTION 'Individual rejection review required' USING ERRCODE='42501';
  END IF;
  RETURN NEW;
 END IF;
 SELECT s.collection_permitted INTO permitted FROM public.news_sources s WHERE s.id=NEW.source_id;
 IF permitted IS DISTINCT FROM true OR NOT prior.accuracy_confirmed OR NOT prior.rights_confirmed THEN
  RAISE EXCEPTION 'Editorial source permission and confirmations required' USING ERRCODE='42501';
 END IF;
 IF prior.reviewed_tx=txid_current() AND prior.reviewer_id=auth.uid() AND prior.decision=NEW.status
    AND public.has_permission('news.edit') AND public.has_permission('news.publish') THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' AND OLD.status='scheduled' AND NEW.status='published' AND unchanged
    AND prior.decision='scheduled' AND OLD.scheduled_at<=now() AND public.is_trusted_backend() THEN RETURN NEW; END IF;
 RAISE EXCEPTION 'Use individual reviewed publication or authorized due scheduler' USING ERRCODE='42501';
END $$;
REVOKE ALL ON FUNCTION fx_editorial_private.guard() FROM PUBLIC,anon,authenticated,service_role;
DROP TRIGGER IF EXISTS zz_editorial_attestation_guard ON public.news_articles;
CREATE TRIGGER zz_editorial_attestation_guard BEFORE INSERT OR UPDATE ON public.news_articles
 FOR EACH ROW EXECUTE FUNCTION fx_editorial_private.guard();

CREATE OR REPLACE FUNCTION public.review_collected_article(p_id uuid,p_changes jsonb,p_accuracy boolean,p_rights boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' SET timezone='UTC' AS $$
DECLARE a public.news_articles%rowtype; n public.news_articles%rowtype; reviewer uuid:=auth.uid(); permitted boolean;
BEGIN
 IF reviewer IS NULL OR NOT public.has_permission('news.edit') OR NOT public.has_permission('news.publish') THEN
  RAISE EXCEPTION 'Individual publication permission required' USING ERRCODE='42501';
 END IF;
 IF jsonb_typeof(p_changes) IS DISTINCT FROM 'object' OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_changes) k WHERE k<>ALL(ARRAY['news_type','slug','title','summary','content','content_origin','key_highlights','featured_image_url','category_id','broker_id','market','market_impact','country','author_name','source_name','original_url','original_published_at','priority','status','needs_review_reason','scheduled_at','is_featured','show_on_home','reading_minutes','seo_title','seo_description','canonical_url','noindex'])) THEN
  RAISE EXCEPTION 'Unsupported editorial fields' USING ERRCODE='22023';
 END IF;
 SELECT * INTO a FROM public.news_articles WHERE id=p_id FOR UPDATE;
 IF NOT FOUND OR a.source_id IS NULL THEN RAISE EXCEPTION 'Collected article unavailable' USING ERRCODE='42501'; END IF;
 n:=jsonb_populate_record(a,p_changes);
 IF n.status NOT IN ('published','scheduled','rejected') THEN RAISE EXCEPTION 'Invalid review decision' USING ERRCODE='22023'; END IF;
 IF n.status='rejected' THEN
  IF nullif(btrim(n.needs_review_reason),'') IS NULL THEN RAISE EXCEPTION 'Rejection reason required' USING ERRCODE='23514'; END IF;
 ELSE
  SELECT collection_permitted INTO permitted FROM public.news_sources WHERE id=a.source_id;
  IF p_accuracy IS DISTINCT FROM true OR p_rights IS DISTINCT FROM true OR permitted IS DISTINCT FROM true
    OR n.original_url IS NULL OR n.original_url !~ '^https://[^/@[:space:]]+([/?#][^[:space:]]*)?$'
    OR n.original_published_at IS NULL OR n.original_published_at>now()
    OR (nullif(btrim(n.summary),'') IS NULL AND nullif(btrim(n.content),'') IS NULL)
    OR (n.status='scheduled' AND (n.scheduled_at IS NULL OR n.scheduled_at<=now())) THEN
    RAISE EXCEPTION 'Accuracy, rights, HTTPS source, date, editorial content and valid schedule required' USING ERRCODE='23514';
  END IF;
 END IF;
 INSERT INTO fx_editorial_private.attestations(article_id,reviewer_id,reviewed_tx,decision,accuracy_confirmed,rights_confirmed,version,rejection_reason)
 VALUES(a.id,reviewer,txid_current(),n.status,coalesce(p_accuracy,false),coalesce(p_rights,false),fx_editorial_private.version(n),case when n.status='rejected' then n.needs_review_reason end);
 UPDATE public.news_articles SET (news_type,slug,title,summary,content,content_origin,key_highlights,featured_image_url,category_id,broker_id,market,market_impact,country,author_name,source_name,original_url,original_published_at,priority,status,needs_review_reason,scheduled_at,is_featured,show_on_home,reading_minutes,seo_title,seo_description,canonical_url,noindex)=(n.news_type,n.slug,n.title,n.summary,n.content,n.content_origin,n.key_highlights,n.featured_image_url,n.category_id,n.broker_id,n.market,n.market_impact,n.country,n.author_name,n.source_name,n.original_url,n.original_published_at,n.priority,n.status,n.needs_review_reason,n.scheduled_at,n.is_featured,n.show_on_home,n.reading_minutes,n.seo_title,n.seo_description,n.canonical_url,n.noindex) WHERE id=p_id;
 RETURN p_id;
END $$;
REVOKE ALL ON FUNCTION public.review_collected_article(uuid,jsonb,boolean,boolean) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.review_collected_article(uuid,jsonb,boolean,boolean) TO authenticated;
COMMIT;
