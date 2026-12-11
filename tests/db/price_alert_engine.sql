begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000071','price-test-a@example.invalid',now(),'{"full_name":"Price Test A"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000072','price-test-b@example.invalid',now(),'{"full_name":"Price Test B"}','{}',now(),now(),'authenticated','authenticated');
update public.notification_preferences set trading=true where user_id in ('10000000-0000-4000-8000-000000000071','10000000-0000-4000-8000-000000000072');
insert into public.price_alert_providers(provider,enabled,terms_url,max_age_seconds) values('isolated_fixture',true,'https://example.invalid/fixture',120);
insert into public.personal_alert_rules(id,user_id,symbol,direction,threshold) values
 ('10000000-0000-4000-8000-000000000073','10000000-0000-4000-8000-000000000071','EURUSD','above',2),
 ('10000000-0000-4000-8000-000000000074','10000000-0000-4000-8000-000000000072','EURUSD','below',2);
set local role service_role;
do $test$
begin
 if public.process_price_alert_observation('isolated_fixture','EURUSD',1,now()-interval '40 seconds')<>0 then raise exception 'baseline triggered';end if;
 if public.process_price_alert_observation('isolated_fixture','EURUSD',3,now()-interval '35 seconds')<>1 then raise exception 'above crossing failed';end if;
 if public.process_price_alert_observation('isolated_fixture','EURUSD',3,now()-interval '35 seconds')<>0 then raise exception 'replay triggered';end if;
 if public.process_price_alert_observation('isolated_fixture','EURUSD',4,now()-interval '30 seconds')<>0 then raise exception 'same-side triggered';end if;
 if public.process_price_alert_observation('isolated_fixture','EURUSD',1,now()-interval '25 seconds')<>1 then raise exception 'below crossing failed';end if;
 update public.personal_alert_rules set enabled=false where id='10000000-0000-4000-8000-000000000073';
 if public.process_price_alert_observation('isolated_fixture','EURUSD',3,now()-interval '20 seconds')<>0 then raise exception 'paused rule triggered';end if;
 update public.personal_alert_rules set enabled=true where id='10000000-0000-4000-8000-000000000073';
 update public.notification_preferences set trading=false where user_id='10000000-0000-4000-8000-000000000072';
 if public.process_price_alert_observation('isolated_fixture','EURUSD',1,now()-interval '15 seconds')<>0 then raise exception 'resume baseline or opt-out triggered';end if;
 if public.process_price_alert_observation('isolated_fixture','EURUSD',3,now()-interval '10 seconds')<>1 then raise exception 'resume crossing failed';end if;
 begin perform public.process_price_alert_observation('isolated_fixture','EURUSD',3,now()-interval '10 minutes');raise exception 'stale accepted';exception when invalid_parameter_value then null;end;
 begin perform public.process_price_alert_observation('isolated_fixture','EURUSD',-1,now());raise exception 'negative accepted';exception when invalid_parameter_value then null;end;
 begin perform public.process_price_alert_observation('unconfigured','EURUSD',3,now());raise exception 'unconfigured accepted';exception when invalid_parameter_value then null;end;
 if (select count(*) from public.price_alert_history where provider='isolated_fixture')<>3 then raise exception 'history mismatch';end if;
 if (select count(*) from public.user_notifications un join public.price_alert_history h on h.notification_id=un.notification_id and h.user_id=un.user_id where h.provider='isolated_fixture')<>3 then raise exception 'delivery mismatch';end if;
end $test$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000071',true);
do $test$
begin
 if (select count(*) from public.price_alert_history where provider='isolated_fixture')<>2 then raise exception 'history ownership failed';end if;
 if has_function_privilege('authenticated','public.process_price_alert_observation(text,text,numeric,timestamptz)','EXECUTE') then raise exception 'public ingestion exposed';end if;
 if has_table_privilege('authenticated','public.price_alert_history','INSERT') then raise exception 'history writable';end if;
end $test$;
reset role;
rollback;
select 'PASS price baseline, above/below, replay, pause/resume, opt-out, invalid/stale/unconfigured, delivery and ownership' as result;
