-- Candidate migration; do not apply to production without release authorization.
begin;
create function public.is_public_offer_evidence(p_url text)
returns boolean language sql immutable security invoker set search_path=''
as $url$
 select coalesce(
   length(p_url)<=2048
   and p_url collate "C" !~ '[^!-~]'
   and strpos(p_url,chr(92))=0
   and length(h.host)<=253
   and h.host !~* '(^|[.])(example[.]com|example[.]net|example[.]org|invalid|test|localhost|local|internal|onion)$',
 false)
 from (select substring(p_url collate "C" from '(?i)^https://([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:[.][a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*[.][a-z]{2,63})(?:[/?#][!-~]*)?$') as host) h;
$url$;
revoke all on function public.is_public_offer_evidence(text) from public;
grant execute on function public.is_public_offer_evidence(text) to anon,authenticated,service_role;
drop policy broker_offer_public_scope on public.broker_promotions;
create policy broker_offer_public_scope on public.broker_promotions as restrictive
 for select to anon,authenticated
 using (public.has_permission('brokers.manage') or
   (status='active' and is_verified and public_listing_permitted
    and legal_entity ~ '[^[:space:]]' and eligible_regions ~ '[^[:space:]]'
    and char_length(legal_entity)<=250 and char_length(eligible_regions)<=500
    and checked_at is not null and isfinite(checked_at) and checked_at<=now()
    and starts_at is not null and ends_at is not null
    and isfinite(starts_at) and isfinite(ends_at)
    and starts_at<=now() and ends_at>now()
    and public.is_public_offer_evidence(source_url)
    and public.is_public_offer_evidence(terms_url)
    and exists(select 1 from public.brokers b where b.id=broker_id and b.status='active' and not b.is_sample)));
commit;
