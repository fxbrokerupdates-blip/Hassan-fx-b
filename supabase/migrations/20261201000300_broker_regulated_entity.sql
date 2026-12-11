-- Existing historic rows remain intact and incomplete rows are no longer shown as checked.
-- Record legal entities explicitly; never infer them from the broker's brand.
alter table public.broker_regulations add column legal_entity text check (legal_entity is null or char_length(trim(legal_entity)) between 1 and 250);
comment on column public.broker_regulations.legal_entity is 'Exact regulated legal entity as listed in the official source; required by recorded-check presentation and admin validation.';
