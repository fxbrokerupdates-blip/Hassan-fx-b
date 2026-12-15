-- Test-only reproduction of observed public collector health contracts, no collectors.
begin;
create table public.market_intelligence_health(provider text primary key,last_attempt timestamptz,last_success timestamptz,last_error text);
create table public.macro_source_health(provider text primary key,last_success timestamptz,last_attempt timestamptz,last_error text);
alter table public.market_intelligence_health enable row level security;
alter table public.macro_source_health enable row level security;
revoke all on public.market_intelligence_health,public.macro_source_health from anon,authenticated;
insert into public.market_intelligence_health(provider,last_attempt,last_success) values('QA intelligence provider',now(),now());
insert into public.macro_source_health(provider,last_attempt,last_error) values('QA macro provider',now(),'QA synthetic failure');
commit;
