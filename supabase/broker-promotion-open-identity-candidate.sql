-- Candidate verified against isolated hosted development on 2026-12-04.
-- No deletes or rewrites; existing duplicates cause a failed migration.
-- Rollback: DROP INDEX public.broker_promotions_open_identity_uidx;
begin;
create unique index broker_promotions_open_identity_uidx on public.broker_promotions (
 broker_id,
 (lower(btrim(regexp_replace(coalesce(legal_entity,''),'[[:space:]]+',' ','g')))),
 (lower(btrim(regexp_replace(title,'[[:space:]]+',' ','g')))),
 (lower(btrim(regexp_replace(coalesce(eligible_regions,''),'[[:space:]]+',' ','g')))),
 starts_at,ends_at
) nulls not distinct where status in ('draft','active');
commit;
