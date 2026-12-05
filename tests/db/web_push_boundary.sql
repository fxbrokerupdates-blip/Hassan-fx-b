begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000121','push-boundary-a@example.invalid',now(),'{"full_name":"Push Test A"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000122','push-boundary-b@example.invalid',now(),'{"full_name":"Push Test B"}','{}',now(),now(),'authenticated','authenticated');
set local role service_role;
do $test$
declare a uuid:='10000000-0000-4000-8000-000000000121';b uuid:='10000000-0000-4000-8000-000000000122'; n uuid; d uuid; ep text:='https://fcm.googleapis.com/fcm/send/ISOLATED_FIXTURE_A'; ep2 text:='https://updates.push.services.mozilla.com/wpush/v2/ISOLATED_FIXTURE_B';
begin
 if not public.register_web_push(a,ep,repeat('A',87),repeat('B',22)) or not public.register_web_push(a,ep2,repeat('C',87),repeat('D',22)) then raise exception 'registration denied';end if;
 if public.register_web_push(b,ep,repeat('E',87),repeat('F',22)) then raise exception 'cross-account endpoint takeover';end if;
 begin perform public.register_web_push(a,'https://127.0.0.1/fcm/send/fixture',repeat('A',87),repeat('B',22));raise exception 'unsafe endpoint accepted';exception when check_violation then null;end;
 insert into public.notifications(title,category,audience,status) values('Isolated push fixture','trading',jsonb_build_object('type','user','user_id',a),'draft') returning id into n;
 if public.deliver_notification(n)<>1 then raise exception 'in-app delivery failed';end if;
 if (select count(*) from public.claim_web_push(20))<>2 then raise exception 'two device claims failed';end if;
 if (select count(*) from public.claim_web_push(20))<>0 then raise exception 'duplicate claim';end if;
 select id into d from public.web_push_deliveries limit 1;
 if not public.web_push_send_allowed(d) then raise exception 'send eligibility failed';end if;
 update public.notification_preferences set push_enabled=false where user_id=a;
 if public.web_push_send_allowed(d) then raise exception 'opt-out ignored';end if;
 perform public.unregister_web_push(b,ep,false);
 if (select count(*) from public.web_push_subscriptions where user_id=a)<>2 then raise exception 'foreign removal';end if;
 perform public.unregister_web_push(a,ep,false);
 if (select count(*) from public.web_push_subscriptions where user_id=a)<>1 then raise exception 'device removal failed';end if;
 perform public.unregister_web_push(a,null,true);
 if exists(select 1 from public.web_push_subscriptions where user_id=a) then raise exception 'all devices opt-out failed';end if;
end $test$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000121',true);
do $$ begin
 if has_table_privilege('authenticated','public.web_push_subscriptions','SELECT') or has_function_privilege('authenticated','public.register_web_push(uuid,text,text,text)','EXECUTE') or has_function_privilege('anon','public.claim_web_push(integer)','EXECUTE') then raise exception 'private push boundary exposed';end if;
end $$;
reset role;
rollback;
select 'PASS service-only registration, two devices, endpoint takeover and unsafe endpoint rejection, in-app targeted claim, dedupe, opt-out and ownership' result;