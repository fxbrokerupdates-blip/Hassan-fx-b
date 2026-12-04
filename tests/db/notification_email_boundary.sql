begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000171','email-boundary-a@example.invalid',now(),'{"full_name":"Email Fixture A"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000172','email-boundary-b@example.invalid',now(),'{"full_name":"Email Fixture B"}','{}',now(),now(),'authenticated','authenticated');
set local role service_role;
do $$ declare a uuid:='10000000-0000-4000-8000-000000000171';b uuid:='10000000-0000-4000-8000-000000000172';n uuid;d uuid; begin
 update public.notification_preferences set email_enabled=(user_id=a),trading=true where user_id in (a,b);
 insert into public.notifications(title,category,channels,audience,status) values('Isolated email fixture','trading',array['in_app','email'],jsonb_build_object('type','all'),'draft') returning id into n;
 perform public.deliver_notification(n);
 select ed.id into d from public.notification_email_deliveries ed join public.user_notifications un on un.id=ed.user_notification_id where un.notification_id=n and un.user_id=a;
 if d is null then raise exception 'email enqueue absent';end if;
 if exists(select 1 from public.notification_email_deliveries ed join public.user_notifications un on un.id=ed.user_notification_id where un.notification_id=n and un.user_id=b) then raise exception 'opt-out enqueued';end if;
 if (select count(*) from public.claim_notification_email(20) where delivery_id=d)<>1 then raise exception 'claim failed';end if;
 if (select count(*) from public.claim_notification_email(20) where delivery_id=d)<>0 then raise exception 'duplicate claim';end if;
 update public.notification_email_deliveries set status='retry',next_attempt_at=now() where id=d;
 if (select attempts from public.claim_notification_email(20) where delivery_id=d)<>2 then raise exception 'retry failed';end if;
 update public.notification_preferences set email_enabled=false where user_id=a;
 if public.notification_email_allowed(d) then raise exception 'optout ignored';end if;
end $$;
reset role;
set local role authenticated;
do $$ begin
 if has_table_privilege('authenticated','public.notification_email_deliveries','SELECT') or has_function_privilege('authenticated','public.claim_notification_email(integer)','EXECUTE') or has_function_privilege('anon','public.notification_email_allowed(uuid)','EXECUTE') then raise exception 'email queue exposed';end if;
end $$;
reset role;
rollback;
select 'PASS email enqueue, opt-in, targeting, durable claim/retry/dedupe, opt-out and private database boundary' result;