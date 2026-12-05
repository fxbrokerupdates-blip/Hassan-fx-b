-- Isolated acceptance after disposable accounts exist. All mutations rollback.
begin;
do $delivery_test$
declare u uuid; a uuid; b uuid; n uuid; future_id uuid; cancel_id uuid; delivered int;
begin
 select id into strict u from public.profiles where email='desktop-member@test.local';
 select id into strict a from public.profiles where email='desktop-admin@test.local';
 select id into strict b from public.brokers where slug='desktop-profile-fixture';
 insert into public.favourite_brokers(user_id,broker_id,notify) values(u,b,true),(a,b,true) on conflict(user_id,broker_id) do update set notify=true;
 update public.notification_preferences set followed_broker=true where user_id in(u,a);
 insert into public.user_feature_access(user_id,feature_key,enabled) values(a,'notifications',false) on conflict(user_id,feature_key) do update set enabled=false;
 insert into public.notifications(title,category,audience,status,scheduled_at)
 values('Isolated scheduled notification','followed_broker',jsonb_build_object('type','broker_followers','broker_id',b),'scheduled',now()-interval '1 minute') returning id into n;
 delivered:=public.deliver_notification(n);
 if delivered<>1 or not exists(select 1 from public.user_notifications where notification_id=n and user_id=u) then raise exception 'Wrong eligible recipients';end if;
 if exists(select 1 from public.user_notifications where notification_id=n and user_id=a) then raise exception 'Disabled notification feature delivered';end if;
 if public.deliver_notification(n)<>1 or (select count(*) from public.user_notifications where notification_id=n)<>1 then raise exception 'Replay dedupe failed';end if;
 insert into public.notifications(title,category,audience,status,scheduled_at)
 values('Future isolated notification','announcement',jsonb_build_object('type','all'),'scheduled',now()+interval '1 hour') returning id into future_id;
 begin perform public.deliver_notification(future_id);raise exception 'Unexpected future delivery';exception when others then if sqlerrm<>'Notification is not due' then raise;end if;end;
 insert into public.notifications(title,category,audience,status) values('Cancelled isolated notification','announcement',jsonb_build_object('type','all'),'cancelled') returning id into cancel_id;
 begin perform public.deliver_notification(cancel_id);raise exception 'Unexpected cancelled delivery';exception when others then if sqlerrm<>'Cancelled notification cannot be delivered' then raise;end if;end;
 update public.notification_preferences set followed_broker=false where user_id=u;
 insert into public.notifications(title,category,audience,status) values('Opt-out fixture','followed_broker',jsonb_build_object('type','broker_followers','broker_id',b),'draft') returning id into n;
 if public.deliver_notification(n)<>0 then raise exception 'Opt-out ignored';end if;
end;
$delivery_test$;
rollback;
select 'PASS notification eligibility, delivery-time preferences, feature access, due-time, cancellation and idempotence';
