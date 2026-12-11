-- Fail unless the isolated baseline reproduces observed production deficiencies.
-- This is representative catalog coverage, not a production snapshot.
do $baseline$
declare t text; c record;
begin
 foreach t in array array['ai_attempt_reservations','economic_alert_preferences','ib_verification_evidence','notification_email_deliveries','price_alert_history','price_alert_latest','price_alert_providers','price_alert_state','web_push_deliveries','web_push_subscriptions'] loop
   if to_regclass('public.'||t) is not null then raise exception 'Legacy table unexpectedly exists: %',t; end if;
 end loop;
 for c in select * from (values ('broker_promotions','checked_at'),('broker_promotions','eligible_regions'),('broker_promotions','legal_entity'),('broker_promotions','public_listing_permitted'),('broker_regulations','legal_entity'),('brokers','profile_facts'),('news_sources','ai_derivatives_permitted'),('personal_alert_rules','rule_revision')) v(tab,col) loop
   if exists(select 1 from information_schema.columns where table_schema='public' and table_name=c.tab and column_name=c.col) then raise exception 'Legacy column unexpectedly exists: %.%',c.tab,c.col; end if;
 end loop;
 if to_regprocedure('public.reserve_ai_attempt(uuid,boolean)') is not null or to_regprocedure('public.member_feature_allowed(text)') is not null or to_regprocedure('public.replace_member_roles(uuid,text[])') is not null or to_regprocedure('public.news_source_url_key(text)') is not null then raise exception 'Candidate RPC already present'; end if;
 if to_regclass('public.broker_regulations_licence_identity_uidx') is not null or to_regclass('public.broker_reviews_one_open_user_review') is not null or to_regclass('public.news_source_excerpt_url_unique') is not null then raise exception 'Candidate index already present'; end if;
 if not exists(select 1 from pg_policies where schemaname='public' and tablename='ib_directory_profiles' and policyname='directory_public' and roles @> array['anon'::name,'authenticated'::name]) then raise exception 'Legacy IB policy differs from observed production'; end if;
 if (select count(*) from public.ai_usage_logs where feature='legacy_release_fixture')<>5 then raise exception 'Missing historical AI fixture'; end if;
end $baseline$;
