-- Read-only security inventory for the isolated stack; no production changes.
begin read only;
do $audit$
declare t text; sig text; r text;
begin
 -- Verify RLS for the complete installed application table inventory,
 -- including the separately reproduced trader, IB and financial schemas.
 for t in select c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relkind in ('r','p') and not c.relrowsecurity
  and not exists(select 1 from pg_depend d where d.classid='pg_class'::regclass and d.objid=c.oid and d.deptype='e')
 loop
  raise exception 'Installed application table without RLS: %',t;
 end loop;
 foreach t in array array['profiles','user_roles','role_permissions','user_feature_access','user_notifications','saved_content','user_collections','collection_items','personal_trade_journal','personal_watchlist','personal_alert_rules','personal_trading_plan','ai_attempt_reservations','ib_directory_profiles','ib_partnership_requests','ib_verification_evidence'] loop
  if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname=t and c.relrowsecurity) then
   raise exception 'Expected RLS missing on %',t;
  end if;
 end loop;
 foreach t in array array['personal_trade_journal','personal_watchlist','personal_alert_rules','personal_trading_plan','ai_attempt_reservations','ib_verification_evidence'] loop
  foreach r in array array['SELECT','INSERT','UPDATE','DELETE'] loop
   if has_table_privilege('anon','public.'||t,r) then raise exception 'Unexpected anonymous grant on %: %',t,r;end if;
  end loop;
 end loop;
 -- Every service-only function declared in the foundation and later quota
 -- migrations must remain uncallable through either browser database role.
 foreach sig in array array[
  'public.rate_limit_hit(text,integer,integer)',
  'public.bootstrap_super_admin(text)',
  'public.analytics_ingest(jsonb,jsonb)',
  'public.analytics_heartbeat(jsonb)',
  'public.analytics_prune_presence(integer)',
  'public.analytics_rollup_day(date)',
  'public.refresh_engagement_scores()',
  'public.try_lock_job(text,integer,boolean)',
  'public.release_job(text,text,text)',
  'public.claim_due_sources(integer,integer,uuid)',
  'public.publish_due_content()',
  'public.purge_analytics(integer)',
  'public.setting_json(text,jsonb)',
  'public.ensure_today_rollup()',
  'public.reserve_ai_attempt(uuid,boolean)',
  'public.ai_quota_status(uuid)'
 ] loop
  if has_function_privilege('anon',sig,'EXECUTE') or has_function_privilege('authenticated',sig,'EXECUTE') or not has_function_privilege('service_role',sig,'EXECUTE') then raise exception 'Private service RPC grants invalid: %',sig;end if;
 end loop;
 if has_function_privilege('anon','public.replace_member_roles(uuid,text[])','EXECUTE') then raise exception 'Anonymous role replacement exposed';end if;
 foreach t in array array['banner_prompts_preview','video_scripts_preview','macro_latest'] loop
  if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname=t and c.reloptions @> array['security_invoker=true']) then raise exception 'Non-invoker exposed view: %',t;end if;
 end loop;
 foreach t in array array['community_posts','community_comments'] loop
  if has_column_privilege('anon','public.'||t,'user_id','SELECT') then raise exception 'Anonymous private community ID grant';end if;
 end loop;
 if has_table_privilege('anon','public.community_post_reports','SELECT') then raise exception 'Anonymous report grant';end if;
 if has_column_privilege('anon','public.ib_directory_profiles','display_name','SELECT') then raise exception 'Legacy IB base table exposed';end if;
 if has_column_privilege('authenticated','public.ib_partnership_requests','message','UPDATE') then raise exception 'Enquiry message update grant';end if;
 if not exists(select 1 from pg_extension e join pg_namespace n on n.oid=e.extnamespace where e.extname='pg_trgm' and n.nspname='extensions') then raise exception 'pg_trgm remains exposed in public';end if;
 if (select count(*) from pg_index i join pg_class c on c.oid=i.indexrelid where c.relname in ('profiles_name_trgm_idx','profiles_email_trgm_idx','brokers_name_trgm_idx') and i.indisvalid and i.indisready)<>3 then raise exception 'Trigram indexes not ready';end if;
 if has_schema_privilege('anon','public','CREATE') or has_schema_privilege('authenticated','public','CREATE') then raise exception 'Untrusted schema creation grant';end if;
 for sig in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname=any(array['admin_overview_stats','analytics_breakdown','analytics_feature_popularity','analytics_funnel','analytics_heatmap','analytics_retention','analytics_timeseries','analytics_top_pages','assert_permission','broker_follower_stats','compute_retention_cohorts','content_performance','deliver_notification','get_leaderboard','get_live_visitors','log_admin_action','notification_stats','segment_user_ids','user_analytics_summary','guard_news_publication','handle_new_user','handle_user_email_change','protect_profile_columns','protect_role_changes','record_editorial_revision']) loop
  if has_function_privilege('anon',sig,'EXECUTE') then raise exception 'Anonymous administrative/trigger RPC exposed: %',sig;end if;
 end loop;
 for sig in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname=any(array['guard_news_publication','handle_new_user','handle_user_email_change','protect_profile_columns','protect_role_changes','record_editorial_revision']) loop
  if has_function_privilege('authenticated',sig,'EXECUTE') then raise exception 'Authenticated trigger RPC exposed: %',sig;end if;
 end loop;
 for sig in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname=any(array['set_updated_at','is_trusted_backend','news_set_updated_at','content_publish_defaults','block_audit_mutation']) and not exists(select 1 from unnest(coalesce(p.proconfig,array[]::text[])) cfg where cfg like 'search_path=%') loop
  raise exception 'Mutable search path: %',sig;
 end loop;
end;
$audit$;
-- Direct SQL parity checks use the same cases as the TypeScript offer policy.
do $offer_urls$
declare u text;
begin
 foreach u in array array['https://broker.co.uk/terms','https://WWW.BROKER.COM/path?x=1#terms','https://sub.broker.com','https://broker.com/a%20b'] loop
  if not public.is_public_offer_evidence(u) then raise exception 'Valid evidence URL denied: %',u;end if;
 end loop;
 foreach u in array array[null,'','https://user@broker.com/','https://broker.com:443/','https://broker.com./','https://-broker.com/','https://broker-.com/','https://example.com/','https://a.example.net/','https://localhost/','https://foo.internal/','https://127.0.0.1/','https://0x7f000001/','https://[::1]/','https://broker.com'||chr(92)||'evil','https://broker.com/a b','https://broker.com/'||chr(10),'http://broker.com/'] loop
  if public.is_public_offer_evidence(u) is distinct from false then raise exception 'Invalid evidence URL accepted';end if;
 end loop;
end;
$offer_urls$;
rollback;
select 'PASS protected-table RLS, anonymous trader/quota grants and private RPC boundary inventory';
