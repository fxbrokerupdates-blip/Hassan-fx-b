begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000081','econ-test-a@example.invalid',now(),'{"full_name":"Econ Test A"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000082','econ-test-b@example.invalid',now(),'{"full_name":"Econ Test B"}','{}',now(),now(),'authenticated','authenticated');
insert into public.user_preferences(user_id,market_categories) values('10000000-0000-4000-8000-000000000081',array['economic_data']),('10000000-0000-4000-8000-000000000082',array['economic_data']) on conflict(user_id) do update set market_categories=excluded.market_categories;
update public.notification_preferences set trading=true where user_id in ('10000000-0000-4000-8000-000000000081','10000000-0000-4000-8000-000000000082');
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000081',true);
insert into public.economic_alert_preferences(currencies,impacts,lead_minutes,event_keys) values(array['USD'],array['Medium'],30,array['economic-reminder:fixture-selected']);
do $$ begin
 begin insert into public.economic_alert_preferences(user_id) values ('10000000-0000-4000-8000-000000000082');raise exception 'foreign prefs allowed';exception when insufficient_privilege then null;end;
end $$;
reset role;
set local role service_role;
do $test$
declare n uuid; delivered int;
begin
 if public.dispatch_personal_economic_event('economic-reminder:fixture-selected','USD','Medium',now()+interval '40 minutes',current_date,'Fixture','Fixture')<>0 then raise exception 'early reminder';end if;
 if public.dispatch_personal_economic_event('economic-reminder:fixture-selected','EUR','Medium',now()+interval '20 minutes',current_date,'Fixture','Fixture')<>0 then raise exception 'currency ignored';end if;
 if public.dispatch_personal_economic_event('economic-reminder:fixture-selected','USD','High',now()+interval '20 minutes',current_date,'Fixture','Fixture')<>0 then raise exception 'impact ignored';end if;
 if public.dispatch_personal_economic_event('economic-reminder:fixture-other','USD','Medium',now()+interval '20 minutes',current_date,'Fixture','Fixture')<>0 then raise exception 'event selection ignored';end if;
 if public.dispatch_personal_economic_event('economic-reminder:fixture-selected','USD','Medium',now()+interval '20 minutes',current_date,'Fixture','Fixture')<>1 then raise exception 'target not delivered';end if;
 if public.dispatch_personal_economic_event('economic-reminder:fixture-selected','USD','Medium',now()+interval '20 minutes',current_date,'Fixture','Fixture')<>0 then raise exception 'replay delivered';end if;
 insert into public.notifications(title,category,audience,dedupe_key) values('Legacy fixture','trading','{"type":"market","market":"economic_data"}','economic-reminder:fixture-legacy') returning id into n;
 delivered:=public.deliver_notification(n);
 if delivered<>1 then raise exception 'wrong legacy recipient count %',delivered;end if;
 if not exists(select 1 from public.user_notifications where notification_id=n and user_id='10000000-0000-4000-8000-000000000082') then raise exception 'wrong legacy recipient';end if;
 update public.economic_alert_preferences set enabled=false,event_keys=array[]::text[] where user_id='10000000-0000-4000-8000-000000000081';
 if public.dispatch_personal_economic_event('economic-reminder:fixture-disabled','USD','Medium',now()+interval '20 minutes',current_date,'Fixture','Fixture')<>0 then raise exception 'disabled preference delivered';end if;
end $test$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000082',true);
do $$ begin
 if exists(select 1 from public.economic_alert_preferences) then raise exception 'cross-account prefs read';end if;
 if has_function_privilege('authenticated','public.dispatch_personal_economic_event(text,text,text,timestamptz,date,text,text)','EXECUTE') then raise exception 'private dispatch exposed';end if;
end $$;
reset role;
rollback;
select 'PASS personalized economic event currency, impact, selected event, timing, opt-out, legacy fallback, dedupe and ownership' result;
