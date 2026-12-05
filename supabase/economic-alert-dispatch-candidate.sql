begin;
create function public.dispatch_personal_economic_event(p_event_key text,p_currency text,p_impact text,p_event_utc timestamptz,p_checked date,p_title text,p_body text) returns integer language plpgsql security invoker set search_path='' as $$
declare e record; n uuid; hits integer:=0;
begin
 if p_event_key is null or p_event_key not like 'economic-reminder:%' or length(p_event_key)>500 or p_currency is null or p_currency not in ('USD','EUR','GBP','JPY','CHF','AUD','CAD','NZD','CNY') or p_impact is null or p_impact not in ('High','Medium') or p_event_utc is null or not isfinite(p_event_utc) or p_checked is null or p_checked>current_date or p_checked<current_date-6 or p_title is null or p_body is null or length(p_title)>160 or length(p_body)>1000 then raise exception 'Invalid economic event' using errcode='22023'; end if;
 if p_event_utc<=now() or p_event_utc>now()+interval '60 minutes' then return 0;end if;
 for e in select ep.user_id from public.economic_alert_preferences ep join public.profiles pr on pr.id=ep.user_id and pr.status='active' and pr.email_verified_at is not null join public.notification_preferences np on np.user_id=ep.user_id and np.trading
 where ep.enabled and p_currency=any(ep.currencies) and p_impact=any(ep.impacts) and (cardinality(ep.event_keys)=0 or p_event_key=any(ep.event_keys)) and p_event_utc<=now()+make_interval(mins=>ep.lead_minutes)
 and not exists(select 1 from public.notifications n0 where n0.dedupe_key='personal-economic:'||ep.user_id||':'||p_event_key)
 and not exists(select 1 from public.user_notifications un join public.notifications n1 on n1.id=un.notification_id where un.user_id=ep.user_id and n1.dedupe_key=p_event_key)
 order by ep.user_id limit 200 for update of ep skip locked
 loop
 n:=null;
 insert into public.notifications(title,body,category,link,audience,channels,dedupe_key,status)
 values(p_title,p_body,'trading','/dashboard/calendar',jsonb_build_object('type','economic_personal','user_id',e.user_id,'currency',p_currency,'impact',p_impact,'event_key',p_event_key,'event_utc',p_event_utc),array['in_app'],'personal-economic:'||e.user_id||':'||p_event_key,'draft') on conflict(dedupe_key) do nothing returning id into n;
 if n is not null then hits=hits+public.deliver_notification(n);end if;
 end loop;
 return hits;
end $$;
revoke all on function public.dispatch_personal_economic_event(text,text,text,timestamptz,date,text,text) from public,anon,authenticated;
grant execute on function public.dispatch_personal_economic_event(text,text,text,timestamptz,date,text,text) to service_role;
commit;
