-- Additive candidate; review and isolated acceptance before any authorized deployment.
begin;
alter table public.broker_promotions
 add column legal_entity text,
 add column eligible_regions text,
 add column public_listing_permitted boolean not null default false,
 add column checked_at timestamptz;
alter table public.broker_promotions add constraint broker_offer_scope_length
 check ((legal_entity is null or char_length(trim(legal_entity)) between 1 and 250)
 and (eligible_regions is null or char_length(trim(eligible_regions)) between 1 and 500));
comment on column public.broker_promotions.public_listing_permitted is 'Editorial confirmation that public listing is allowed by the terms; invitation-only or prohibited publicity remains false.';
-- Preserve existing permissive staff/owner policies; this additional restrictive
-- public read gate prevents direct API exposure of non-public offer rows.
create policy broker_offer_public_scope on public.broker_promotions as restrictive
 for select to anon,authenticated
 using (public.has_permission('brokers.manage') or
   (status='active' and is_verified and public_listing_permitted
    and legal_entity is not null and eligible_regions is not null
    and checked_at is not null and checked_at<=now()
    and starts_at<=now() and ends_at>now()));
commit;
