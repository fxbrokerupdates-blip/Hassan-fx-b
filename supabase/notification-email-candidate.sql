begin;
create table public.notification_email_deliveries(
 id uuid primary key default gen_random_uuid(),user_notification_id uuid not null unique references public.user_notifications(id) on delete cascade,
 recipient text not null check(length(recipient) between 3 and 254),status text not null default 'pending' check(status in ('pending','claimed','retry','sent','failed','suppressed')),
 attempts int not null default 0 check(attempts between 0 and 3),created_at timestamptz not null default now(),next_attempt_at timestamptz not null default now(),
 claimed_at timestamptz,finished_at timestamptz,response_status int check(response_status between 100 and 599)
);
alter table public.notification_email_deliveries enable row level security;
revoke all on public.notification_email_deliveries from public,anon,authenticated;
grant select,insert,update,delete on public.notification_email_deliveries to service_role;
create index notification_email_due_idx on public.notification_email_deliveries(next_attempt_at) where status in ('pending','retry');
create function public.enqueue_notification_email() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 insert into public.notification_email_deliveries(user_notification_id,recipient)
 select new.id,p.email from public.profiles p
 join public.notification_preferences np on np.user_id=p.id and np.email_enabled
 join public.notifications n on n.id=new.notification_id and 'email'=any(n.channels)
 where p.id=new.user_id and p.status='active' and p.email_verified_at is not null and p.email is not null and length(p.email) between 3 and 254
 on conflict(user_notification_id) do nothing;
 return new;
end $$;
create trigger enqueue_notification_email after insert on public.user_notifications for each row execute function public.enqueue_notification_email();
create function public.notification_email_allowed(p_delivery uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.notification_email_deliveries d join public.user_notifications un on un.id=d.user_notification_id
 join public.profiles p on p.id=un.user_id and p.status='active' and p.email_verified_at is not null and p.email=d.recipient
 join public.notification_preferences np on np.user_id=p.id and np.email_enabled
 join public.notifications n on n.id=un.notification_id and n.status='sent' and 'email'=any(n.channels)
 where d.id=p_delivery and d.created_at>now()-interval '12 hours'
 and coalesce((select enabled from public.feature_flags where key='notifications'),true)
 and not exists(select 1 from public.user_feature_access a where a.user_id=p.id and a.feature_key='notifications' and not a.enabled)
 and (n.category='account' or case n.category when 'breaking_broker' then np.breaking_broker when 'trading' then np.trading when 'new_prompt' then np.new_prompt when 'new_script' then np.new_script when 'followed_broker' then np.followed_broker else np.announcement end))
$$;
create function public.claim_notification_email(p_limit int default 8) returns table(delivery_id uuid,recipient text,attempts int) language plpgsql security invoker set search_path='' as $$
begin
 update public.notification_email_deliveries d set status=case when d.attempts>=3 or d.created_at<=now()-interval '12 hours' then 'failed' else 'retry' end,next_attempt_at=now()
 where d.status='claimed' and d.claimed_at<now()-interval '5 minutes';
 update public.notification_email_deliveries d set status='suppressed',finished_at=now() where d.status in ('pending','retry') and d.next_attempt_at<=now() and not public.notification_email_allowed(d.id);
 return query with due as (
 select d.id from public.notification_email_deliveries d where d.status in ('pending','retry') and d.attempts<3 and d.next_attempt_at<=now() order by d.next_attempt_at,d.id for update skip locked limit greatest(0,least(coalesce(p_limit,0),20))
 ) update public.notification_email_deliveries d set status='claimed',attempts=d.attempts+1,claimed_at=now() from due where d.id=due.id returning d.id,d.recipient,d.attempts;
end $$;
revoke all on function public.enqueue_notification_email(),public.notification_email_allowed(uuid),public.claim_notification_email(int) from public,anon,authenticated;
grant execute on function public.enqueue_notification_email(),public.notification_email_allowed(uuid),public.claim_notification_email(int) to service_role;
commit;