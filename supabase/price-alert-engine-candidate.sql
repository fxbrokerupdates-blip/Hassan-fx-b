-- Service-only, fail-closed price crossing engine. No provider enabled by default.
begin;
alter table public.personal_alert_rules add column rule_revision uuid not null default gen_random_uuid();
create function public.reset_price_rule_revision() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if tg_op='INSERT' then new.rule_revision=gen_random_uuid();
 elsif (new.symbol,new.direction,new.threshold,new.enabled,new.user_id) is distinct from (old.symbol,old.direction,old.threshold,old.enabled,old.user_id) then new.rule_revision=gen_random_uuid();
 else new.rule_revision=old.rule_revision; end if;
 return new;
end $$;
revoke all on function public.reset_price_rule_revision() from public,anon,authenticated;
create trigger price_rule_revision before insert or update on public.personal_alert_rules for each row execute function public.reset_price_rule_revision();
create table public.price_alert_providers(provider text primary key check(provider ~ '^[a-z0-9_-]{1,50}$'), enabled boolean not null default false, terms_url text not null, max_age_seconds integer not null check(max_age_seconds between 10 and 900), check(terms_url like 'https://%'));
create table public.price_alert_latest(symbol text primary key,provider text not null references public.price_alert_providers(provider),observed_at timestamptz not null,price numeric not null check(price>0 and price<=1000000000000));
create table public.price_alert_state(rule_id uuid primary key references public.personal_alert_rules(id) on delete cascade,revision uuid not null,provider text not null,observed_at timestamptz not null,price numeric not null);
create table public.price_alert_history(id uuid primary key default gen_random_uuid(),rule_id uuid references public.personal_alert_rules(id) on delete set null,user_id uuid not null references public.profiles(id) on delete cascade,revision uuid not null,symbol text not null,direction text not null,threshold numeric not null,price numeric not null,observed_at timestamptz not null,provider text not null,notification_id uuid references public.notifications(id) on delete set null, unique(revision,provider,observed_at));
do $$ declare t text;begin foreach t in array array['price_alert_providers','price_alert_latest','price_alert_state','price_alert_history'] loop
 execute format('alter table public.%I enable row level security',t);
 execute format('revoke all on public.%I from public,anon,authenticated',t);
 execute format('grant select,insert,update,delete on public.%I to service_role',t);
end loop;end $$;
grant select on public.price_alert_history to authenticated;
create policy price_alert_history_owner on public.price_alert_history for select to authenticated using(user_id=(select auth.uid()));
create function public.process_price_alert_observation(p_provider text,p_symbol text,p_price numeric,p_observed_at timestamptz) returns integer language plpgsql security invoker set search_path='' as $$
declare cfg public.price_alert_providers; r public.personal_alert_rules; prev public.price_alert_state; n uuid; hits integer:=0;
begin
 select * into cfg from public.price_alert_providers where provider=p_provider and enabled;
 if not found then raise exception 'Authorized live provider unavailable' using errcode='22023'; end if;
 if p_symbol is null or p_symbol not in ('EURUSD','GBPUSD','USDJPY','AUDUSD','NZDUSD','USDCAD','USDCHF','GBPJPY') or p_price is null or not(p_price>0 and p_price<=1000000000000) or p_observed_at is null or not isfinite(p_observed_at) or p_observed_at>clock_timestamp() or p_observed_at<clock_timestamp()-make_interval(secs=>cfg.max_age_seconds) then raise exception 'Invalid or stale observation' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('price-alert:'||p_symbol,0));
 if exists(select 1 from public.price_alert_latest where symbol=p_symbol and observed_at>=p_observed_at) then return 0; end if;
 insert into public.price_alert_latest(symbol,provider,observed_at,price) values(p_symbol,p_provider,p_observed_at,p_price)
 on conflict(symbol) do update set provider=excluded.provider,observed_at=excluded.observed_at,price=excluded.price;
 for r in select ar.* from public.personal_alert_rules ar join public.profiles p on p.id=ar.user_id where ar.symbol=p_symbol and ar.enabled and p.status='active' and p.email_verified_at is not null order by ar.id for update of ar loop
 select * into prev from public.price_alert_state where rule_id=r.id;
 if found and prev.revision=r.rule_revision and prev.provider=p_provider and prev.observed_at>=p_observed_at-make_interval(secs=>cfg.max_age_seconds*2)
 and ((r.direction='above' and prev.price<r.threshold and p_price>=r.threshold) or (r.direction='below' and prev.price>r.threshold and p_price<=r.threshold))
 and exists(select 1 from public.notification_preferences np where np.user_id=r.user_id and np.trading)
 and coalesce((select enabled from public.feature_flags where key='notifications'),true)
 and not exists(select 1 from public.user_feature_access a where a.user_id=r.user_id and a.feature_key='notifications' and not a.enabled)
 then
 insert into public.notifications(title,body,category,link,audience,channels,dedupe_key,status)
 values(r.symbol||' price level crossed',r.symbol||' '||r.direction||' '||r.threshold||'; observed '||p_price||' at '||p_observed_at||' from '||p_provider||'. Not an executable quote or trade instruction.','trading','/dashboard/trader',jsonb_build_object('type','user','user_id',r.user_id),array['in_app'],'price-alert:'||r.rule_revision||':'||p_provider||':'||extract(epoch from p_observed_at),'draft') returning id into n;
 if public.deliver_notification(n)>0 then
 insert into public.price_alert_history(rule_id,user_id,revision,symbol,direction,threshold,price,observed_at,provider,notification_id)
 values(r.id,r.user_id,r.rule_revision,r.symbol,r.direction,r.threshold,p_price,p_observed_at,p_provider,n);
 hits=hits+1;
 end if;
 end if;
 insert into public.price_alert_state(rule_id,revision,provider,observed_at,price) values(r.id,r.rule_revision,p_provider,p_observed_at,p_price)
 on conflict(rule_id) do update set revision=excluded.revision,provider=excluded.provider,observed_at=excluded.observed_at,price=excluded.price;
 end loop;
 return hits;
end $$;
revoke all on function public.process_price_alert_observation(text,text,numeric,timestamptz) from public,anon,authenticated;
grant execute on function public.process_price_alert_observation(text,text,numeric,timestamptz) to service_role;
commit;
