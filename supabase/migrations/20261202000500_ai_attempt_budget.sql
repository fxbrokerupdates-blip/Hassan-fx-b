-- Candidate only. Serialize actual provider attempt reservations across server instances.
begin;
create table public.ai_attempt_reservations(
 id bigint generated always as identity primary key,
 user_id uuid references public.profiles(id) on delete set null,
 created_at timestamptz not null default now()
);
create index ai_attempts_created_idx on public.ai_attempt_reservations(created_at);
create index ai_attempts_user_created_idx on public.ai_attempt_reservations(user_id,created_at);
alter table public.ai_attempt_reservations enable row level security;
revoke all on public.ai_attempt_reservations from public,anon,authenticated;
grant select,insert,delete on public.ai_attempt_reservations to service_role;
grant usage,select on sequence public.ai_attempt_reservations_id_seq to service_role;
-- Preserve current-month consumption on transition. No provider call is made.
insert into public.ai_attempt_reservations(user_id,created_at)
 select user_id,created_at from public.ai_usage_logs where status<>'not_configured'
 and created_at>=date_trunc('month',now() at time zone 'UTC') at time zone 'UTC';
create or replace function public.reserve_ai_attempt(p_user uuid,p_enforce_user_limit boolean)
returns boolean language plpgsql security invoker set search_path='' as $quota$
declare cfg public.ai_provider_settings; lim int; today timestamptz; month_start timestamptz;
begin
 perform pg_advisory_xact_lock(84921,1);
 select * into cfg from public.ai_provider_settings where id=1;
 if cfg.id is null or not cfg.enabled then return false;end if;
 today:=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC';
 month_start:=date_trunc('month',now() at time zone 'UTC') at time zone 'UTC';
 if p_user is not null then
  select coalesce(ai_daily_limit,cfg.per_user_daily_limit) into lim from public.profiles where id=p_user and status='active';
  if lim is null then return false;end if;
 elsif p_enforce_user_limit then return false;
 end if;
 if (select count(*) from public.ai_attempt_reservations where created_at>=today)>=cfg.global_daily_limit or
    (select count(*) from public.ai_attempt_reservations where created_at>=month_start)>=cfg.global_monthly_limit then return false;end if;
 if p_enforce_user_limit and (select count(*) from public.ai_attempt_reservations where user_id=p_user and created_at>=today)>=lim then return false;end if;
 insert into public.ai_attempt_reservations(user_id) values(p_user);
 return true;
end;
$quota$;
revoke all on function public.reserve_ai_attempt(uuid,boolean) from public,anon,authenticated;
grant execute on function public.reserve_ai_attempt(uuid,boolean) to service_role;
create or replace function public.ai_quota_status(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $status$
declare cfg public.ai_provider_settings; lim int; today timestamptz; month_start timestamptz; u int; d int; m int;
begin
 select * into cfg from public.ai_provider_settings where id=1;
 today:=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC';
 month_start:=date_trunc('month',now() at time zone 'UTC') at time zone 'UTC';
 select coalesce(ai_daily_limit,cfg.per_user_daily_limit) into lim from public.profiles where id=p_user and status='active';
 select count(*) into u from public.ai_attempt_reservations where user_id=p_user and created_at>=today;
 select count(*) into d from public.ai_attempt_reservations where created_at>=today;
 select count(*) into m from public.ai_attempt_reservations where created_at>=month_start;
 return jsonb_build_object('user_limit',coalesce(lim,0),'user_used',u,'global_day',d,'global_day_limit',cfg.global_daily_limit,
 'global_month',m,'global_month_limit',cfg.global_monthly_limit,'allowed',coalesce(cfg.enabled and lim is not null and u<lim and d<cfg.global_daily_limit and m<cfg.global_monthly_limit,false));
end;
$status$;
revoke all on function public.ai_quota_status(uuid) from public,anon,authenticated;
grant execute on function public.ai_quota_status(uuid) to service_role;
commit;
