-- Candidate: preserve existing permission guard, row lock and dedupe; validate delivery-time eligibility.
begin;
create or replace function public.deliver_notification(p_notification uuid)
returns int language plpgsql security definer set search_path = '' as $delivery$
declare n public.notifications; v_count int;
begin
  if not (public.has_permission('notifications.manage') or public.is_trusted_backend()) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  select * into n from public.notifications where id = p_notification for update;
  if n.id is null then raise exception 'Notification not found'; end if;
  if n.status = 'sent' then return n.recipients; end if;
  if n.status='cancelled' then raise exception 'Cancelled notification cannot be delivered';end if;
  if n.scheduled_at is not null and n.scheduled_at>now() then raise exception 'Notification is not due';end if;
  update public.notifications set status = 'sending' where id = n.id;

  insert into public.user_notifications (notification_id, user_id)
  select n.id, t.uid from (
    select p.id as uid from public.profiles p where p.status = 'active' and (n.audience->>'type') = 'all'
    union select s.user_id from public.segment_user_ids(
      (select rules from public.user_segments where id = nullif(n.audience->>'segment_id','')::uuid)) s
      where (n.audience->>'type') = 'segment'
    union select f.user_id from public.favourite_brokers f
      where (n.audience->>'type') = 'broker_followers' and f.broker_id = nullif(n.audience->>'broker_id','')::uuid and f.notify
    union select up.user_id from public.user_preferences up
      where (n.audience->>'type') = 'market' and (n.audience->>'market') = any(up.market_categories)
    union select nullif(n.audience->>'user_id','')::uuid where (n.audience->>'type') = 'user'
  ) t
  join public.profiles p on p.id=t.uid and p.status='active'
  join public.notification_preferences np on np.user_id = t.uid
  where coalesce((select enabled from public.feature_flags where key='notifications'),true)
    and not exists(select 1 from public.user_feature_access a where a.user_id=t.uid and a.feature_key='notifications' and not a.enabled)
    and (n.category = 'account' or (case n.category
      when 'breaking_broker' then np.breaking_broker when 'trading' then np.trading when 'new_prompt' then np.new_prompt
      when 'new_script' then np.new_script when 'followed_broker' then np.followed_broker else np.announcement end))
  on conflict (notification_id, user_id) do nothing;
  get diagnostics v_count = row_count;

  update public.notifications set status = 'sent', sent_at = now(),
    recipients = (select count(*) from public.user_notifications where notification_id = n.id)
  where id = n.id;
  return v_count;
end;
$delivery$;


commit;
