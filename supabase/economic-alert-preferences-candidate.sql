begin;
create table public.economic_alert_preferences(
 user_id uuid primary key default auth.uid() references public.profiles(id) on delete cascade,
 enabled boolean not null default true,
 currencies text[] not null default array['USD','EUR'] check(currencies <@ array['USD','EUR','GBP','JPY','CHF','AUD','CAD','NZD','CNY'] and cardinality(currencies)<=9 and array_position(currencies,null) is null),
 impacts text[] not null default array['High'] check(impacts <@ array['High','Medium'] and cardinality(impacts)<=2 and array_position(impacts,null) is null),
 event_keys text[] not null default array[]::text[] check(cardinality(event_keys)<=50 and array_position(event_keys,null) is null and length(event_keys::text)<=10000),
 lead_minutes integer not null default 30 check(lead_minutes in (15,30,60)),
 updated_at timestamptz not null default now()
);
alter table public.economic_alert_preferences enable row level security;
revoke all on public.economic_alert_preferences from public,anon,authenticated;
grant select,insert,update,delete on public.economic_alert_preferences to authenticated,service_role;
create policy economic_preferences_owner_read on public.economic_alert_preferences for select to authenticated using(user_id=(select auth.uid()));
create policy economic_preferences_owner_insert on public.economic_alert_preferences for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null));
create policy economic_preferences_owner_update on public.economic_alert_preferences for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()) and exists(select 1 from public.profiles p where p.id=auth.uid() and p.status='active' and p.email_verified_at is not null));
create policy economic_preferences_owner_delete on public.economic_alert_preferences for delete to authenticated using(user_id=(select auth.uid()));
CREATE OR REPLACE FUNCTION public.deliver_notification(p_notification uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      and (coalesce(n.dedupe_key,'') not like 'economic-reminder:%' or not exists(select 1 from public.economic_alert_preferences ep where ep.user_id=up.user_id))
    union select nullif(n.audience->>'user_id','')::uuid where (n.audience->>'type') = 'user'
    union select ep.user_id from public.economic_alert_preferences ep
      where n.audience->>'type'='economic_personal' and ep.user_id=nullif(n.audience->>'user_id','')::uuid
        and ep.enabled and (n.audience->>'currency')=any(ep.currencies) and (n.audience->>'impact')=any(ep.impacts)
        and (cardinality(ep.event_keys)=0 or (n.audience->>'event_key')=any(ep.event_keys))
        and (n.audience->>'event_utc')::timestamptz>now() and (n.audience->>'event_utc')::timestamptz<=now()+make_interval(mins=>ep.lead_minutes)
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
$function$
;
commit;
