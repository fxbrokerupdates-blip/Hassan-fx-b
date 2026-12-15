begin;
-- Transaction-only authorization acceptance. Never install a real test account.
insert into auth.users(id,email,raw_user_meta_data) values ('00000000-0000-4000-8000-000000000086','news-admin-acceptance@example.invalid','{}'),('00000000-0000-4000-8000-000000000087','news-member-acceptance@example.invalid','{}');
insert into public.user_roles(user_id,role_key) values('00000000-0000-4000-8000-000000000086','news_manager');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000086',true);
do $test$
begin
 if not public.has_permission('sources.manage') or not public.has_permission('news.edit') or not public.has_permission('jobs.manage') then raise exception 'Expected News Manager permissions absent';end if;
 if (public.news_engine_inventory()->>'total')::int<=0 or jsonb_array_length(public.news_engine_edge_health()->'sources')<=0 or public.news_engine_hybrid_health()->>'published' is null or public.news_engine_bulk_health()->'plan' is null or public.news_engine_corrections(30) is null then raise exception 'Authorized health payload absent';end if;
 if (public.news_engine_rights_page(0,25,'','')->>'total')::int<=0 or jsonb_array_length(public.news_engine_rights_page(0,25,'','')->'rows')>25 or has_column_privilege('authenticated','fx_news_evidence.rights_policy_pages','lease','select') then raise exception 'Rights evidence payload or secrecy failed';end if;
 if not public.news_engine_edge_pause() or (public.news_engine_edge_health()->>'enabled')::boolean then raise exception 'Authorized pause not reflected';end if;
 if has_column_privilege('authenticated','fx_news_evidence.edge_config','token','select') or has_function_privilege('authenticated','public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)','execute') or has_function_privilege('authenticated','public.news_probe_scheduled_claim()','execute') then raise exception 'Private worker capability exposed';end if;
end $test$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000087',true);
do $test$
begin
 begin perform public.news_engine_hybrid_health(); raise exception 'Member could access health';exception when insufficient_privilege then null;end;
 begin perform public.news_engine_edge_health(); raise exception 'Member could access edge health';exception when insufficient_privilege then null;end;
 begin perform public.news_engine_inventory(); raise exception 'Member could access source inventory';exception when insufficient_privilege then null;end;
 begin perform public.news_engine_bulk_health(); raise exception 'Member could access bulk health';exception when insufficient_privilege then null;end;
 begin perform public.news_engine_corrections(30); raise exception 'Member could access corrections';exception when insufficient_privilege then null;end;
 begin perform public.news_engine_edge_pause(); raise exception 'Member could pause';exception when insufficient_privilege then null;end;
 begin perform public.news_engine_rights_page(0,25,'',''); raise exception 'Member could access rights evidence';exception when insufficient_privilege then null;end;
 begin perform public.news_engine_bulk_import('[]'::jsonb); raise exception 'Member could import';exception when insufficient_privilege then null;end;
end $test$;
reset role;
select 'PASS' admin_and_member_role_acceptance;
rollback;