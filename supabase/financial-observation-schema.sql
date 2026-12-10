-- Reproduction of existing public read-only financial observation schema, isolated tests only.
-- Not a new production migration. No provider requests or synthetic production data.
begin;
create table public.fx_reference_rates(
 currency text not null check(currency in ('USD','GBP','JPY','AUD','NZD','CAD','CHF')),
 period date not null, units_per_eur numeric not null check(units_per_eur>0 and units_per_eur<100000),
 fetched_at timestamptz not null default now(), primary key(currency,period)
);
create table public.cot_currency_positions(
 currency text not null check(currency in ('EUR','GBP','JPY','AUD','NZD','CAD','CHF')),
 period date not null,open_interest bigint not null check(open_interest>0),
 asset_long bigint not null check(asset_long>=0),asset_short bigint not null check(asset_short>=0),
 leveraged_long bigint not null check(leveraged_long>=0),leveraged_short bigint not null check(leveraged_short>=0),
 fetched_at timestamptz not null default now(),primary key(currency,period),
 check(greatest(asset_long,asset_short,leveraged_long,leveraged_short)<=open_interest)
);
create table public.macro_observations(
 provider text not null check(provider in ('BIS','World Bank','ECB')),
 area text not null check(area in ('US','XM','GB','JP','AU','NZ','CA','CH')),
 indicator text not null check(indicator in ('policy_rate','gdp_growth','inflation','unemployment','deposit_rate')),
 period date not null,value numeric not null check(value between -100 and 1000),
 fetched_at timestamptz not null default now(),primary key(provider,area,indicator,period)
);
create view public.macro_latest with(security_invoker=true) as
 select distinct on(provider,area,indicator) provider,area,indicator,period,value,fetched_at
 from public.macro_observations order by provider,area,indicator,period desc;
alter table public.fx_reference_rates enable row level security;
alter table public.cot_currency_positions enable row level security;
alter table public.macro_observations enable row level security;
create policy fx_public_read on public.fx_reference_rates for select to anon,authenticated using(true);
create policy cot_public_read on public.cot_currency_positions for select to anon,authenticated using(true);
create policy macro_public_read on public.macro_observations for select to anon,authenticated using(true);
revoke all on public.fx_reference_rates,public.cot_currency_positions,public.macro_observations,public.macro_latest from anon,authenticated;
grant select on public.fx_reference_rates,public.cot_currency_positions,public.macro_observations,public.macro_latest to anon,authenticated;
grant all on public.fx_reference_rates,public.cot_currency_positions,public.macro_observations to service_role;
commit;
