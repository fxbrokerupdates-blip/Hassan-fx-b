begin;
-- Staff retire offers through status changes; ordinary browser roles must not erase the evidence.
revoke delete on public.broker_promotions from anon,authenticated,public;
commit;
