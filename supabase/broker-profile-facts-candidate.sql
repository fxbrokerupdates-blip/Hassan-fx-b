-- Add only public source-backed facts; never store private notes here.
begin;
alter table public.brokers add column if not exists profile_facts jsonb not null default '[]'::jsonb;
alter table public.brokers add constraint brokers_profile_facts_shape check (jsonb_typeof(profile_facts)='array' and jsonb_array_length(profile_facts)<=150);
commit;
