-- Run only against isolated development. psql -v ON_ERROR_STOP=1 -f this file
begin;
\ir ../supabase/initial30-broker-launch-boundary-candidate.sql
update public.brokers set last_verified_at=null where not is_sample;
set local role anon;
do $test$ begin
 if (select count(*) from public.brokers)<>0 then raise exception 'incomplete broker leaked'; end if;
 if (select count(*) from public.broker_regulations)<>0 or (select count(*) from public.broker_profile_sources)<>0 or (select count(*) from public.broker_promotions)<>0 or (select count(*) from public.ib_programs)<>0 or (select count(*) from public.broker_reviews)<>0 then raise exception 'hidden child leaked'; end if;
end $test$;
reset role;
update public.brokers set last_verified_at=now() where slug in ('justmarkets','key-to-trading');
set local role anon;
do $test$ begin
 if (select count(*) from public.brokers)<>1 or not exists(select 1 from public.brokers where slug='justmarkets') then raise exception 'shortlist gate failed'; end if;
 if exists(select 1 from public.broker_regulations r where not exists(select 1 from public.brokers b where b.id=r.broker_id)) then raise exception 'regulator leak'; end if;
 if exists(select 1 from public.broker_profile_sources r where not exists(select 1 from public.brokers b where b.id=r.broker_id)) then raise exception 'source leak'; end if;
 if exists(select 1 from public.ib_programs r where not exists(select 1 from public.brokers b where b.id=r.broker_id)) then raise exception 'IB leak'; end if;
end $test$;
reset role;
do $test$ begin
 if (select count(*) from public.brokers where not is_sample)<>100 then raise exception 'inventory changed'; end if;
end $test$;
rollback;
