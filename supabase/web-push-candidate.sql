begin;
create table public.web_push_subscriptions(
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 endpoint text not null unique check(length(endpoint)<=2048 and endpoint ~ '^https://(fcm[.]googleapis[.]com/fcm/send/|updates[.]push[.]services[.]mozilla[.]com/wpush/v[12]/|web[.]push[.]apple[.]com/)[A-Za-z0-9._~%/+=:-]+$'),
 p256dh text not null check(p256dh ~ '^[A-Za-z0-9_-]{87}$'),
 auth_key text not null check(auth_key ~ '^[A-Za-z0-9_-]{22}$'),
 created_at timestamptz not null default now(),
 last_seen_at timestamptz not null default now()
);
create index web_push_subscriptions_user_idx on public.web_push_subscriptions(user_id);
create table public.web_push_deliveries(
 id uuid primary key default gen_random_uuid(),
 subscription_id uuid not null references public.web_push_subscriptions(id) on delete cascade,
 user_notification_id uuid not null references public.user_notifications(id) on delete cascade,
 status text not null default 'claimed' check(status in ('claimed','sent','failed','invalid','suppressed')),
 claimed_at timestamptz not null default now(),
 finished_at timestamptz,
 response_status int check(response_status between 100 and 599),
 unique(subscription_id,user_notification_id)
);
alter table public.web_push_subscriptions enable row level security;
alter table public.web_push_deliveries enable row level security;
revoke all on public.web_push_subscriptions,public.web_push_deliveries from public,anon,authenticated;
grant select,insert,update,delete on public.web_push_subscriptions,public.web_push_deliveries to service_role;
create function public.register_web_push(p_user uuid,p_endpoint text,p_p256dh text,p_auth text) returns boolean language plpgsql security invoker set search_path='' as $$
declare existing uuid;
begin
 if not exists(select 1 from public.profiles p where p.id=p_user and p.status='active' and p.email_verified_at is not null)
 or not coalesce((select enabled from public.feature_flags where key='notifications'),true)
 or exists(select 1 from public.user_feature_access where user_id=p_user and feature_key='notifications' and not enabled) then return false;end if;
 perform pg_advisory_xact_lock(hashtextextended('web-push-user:'||p_user,0));
 select user_id into existing from public.web_push_subscriptions where endpoint=p_endpoint for update;
 if found and existing<>p_user then return false;end if;
 if existing is null and (select count(*) from public.web_push_subscriptions where user_id=p_user)>=10 then return false;end if;
 insert into public.web_push_subscriptions(user_id,endpoint,p256dh,auth_key) values(p_user,p_endpoint,p_p256dh,p_auth)
 on conflict(endpoint) do update set p256dh=excluded.p256dh,auth_key=excluded.auth_key,last_seen_at=now() where web_push_subscriptions.user_id=excluded.user_id;
 if not found then return false;end if;
 insert into public.notification_preferences(user_id,push_enabled) values(p_user,true) on conflict(user_id) do update set push_enabled=true;
 return true;
end $$;
create function public.unregister_web_push(p_user uuid,p_endpoint text,p_all boolean) returns boolean language plpgsql security invoker set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended('web-push-user:'||p_user,0));
 delete from public.web_push_subscriptions where user_id=p_user and (p_all or endpoint=p_endpoint);
 if p_all or not exists(select 1 from public.web_push_subscriptions where user_id=p_user) then
 update public.notification_preferences set push_enabled=false where user_id=p_user;
 end if;
 return true;
end $$;
-- A durable claim is made before contacting a provider. No automatic replay of ambiguous delivery.
create function public.claim_web_push(p_limit integer default 20) returns table(delivery_id uuid,subscription_id uuid,endpoint text,p256dh text,auth_key text) language sql security invoker set search_path='' as $$
 with eligible as (
 select s.id sid,un.id nid from public.web_push_subscriptions s
 join public.user_notifications un on un.user_id=s.user_id and un.created_at>=s.created_at and un.created_at>now()-interval '1 day'
 join public.notifications n on n.id=un.notification_id and n.status='sent'
 join public.profiles p on p.id=s.user_id and p.status='active' and p.email_verified_at is not null
 join public.notification_preferences np on np.user_id=s.user_id and np.push_enabled
 where un.read_at is null and coalesce((select enabled from public.feature_flags where key='notifications'),true)
 and not exists(select 1 from public.user_feature_access a where a.user_id=s.user_id and a.feature_key='notifications' and not a.enabled)
 and (n.category='account' or case n.category when 'breaking_broker' then np.breaking_broker when 'trading' then np.trading when 'new_prompt' then np.new_prompt when 'new_script' then np.new_script when 'followed_broker' then np.followed_broker else np.announcement end)
 and not exists(select 1 from public.web_push_deliveries d where d.subscription_id=s.id and d.user_notification_id=un.id)
 order by un.created_at,s.id limit greatest(0,least(coalesce(p_limit,0),50))
 ), claimed as (
 insert into public.web_push_deliveries(subscription_id,user_notification_id)
 select sid,nid from eligible on conflict(subscription_id,user_notification_id) do nothing
 returning id,web_push_deliveries.subscription_id
 )
 select c.id,s.id,s.endpoint,s.p256dh,s.auth_key from claimed c join public.web_push_subscriptions s on s.id=c.subscription_id
$$;
-- Recheck preference and eligibility immediately before each external send.
create function public.web_push_send_allowed(p_delivery uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.web_push_deliveries d
 join public.web_push_subscriptions s on s.id=d.subscription_id
 join public.user_notifications un on un.id=d.user_notification_id and un.user_id=s.user_id and un.read_at is null
 join public.notifications n on n.id=un.notification_id and n.status='sent'
 join public.profiles p on p.id=s.user_id and p.status='active' and p.email_verified_at is not null
 join public.notification_preferences np on np.user_id=s.user_id and np.push_enabled
 where d.id=p_delivery and d.status='claimed' and d.claimed_at>now()-interval '5 minutes'
 and coalesce((select enabled from public.feature_flags where key='notifications'),true)
 and not exists(select 1 from public.user_feature_access a where a.user_id=s.user_id and a.feature_key='notifications' and not a.enabled)
 and (n.category='account' or case n.category when 'breaking_broker' then np.breaking_broker when 'trading' then np.trading when 'new_prompt' then np.new_prompt when 'new_script' then np.new_script when 'followed_broker' then np.followed_broker else np.announcement end))
$$;
revoke all on function public.register_web_push(uuid,text,text,text),public.unregister_web_push(uuid,text,boolean),public.claim_web_push(integer),public.web_push_send_allowed(uuid) from public,anon,authenticated;
grant execute on function public.register_web_push(uuid,text,text,text),public.unregister_web_push(uuid,text,boolean),public.claim_web_push(integer),public.web_push_send_allowed(uuid) to service_role;
commit;
