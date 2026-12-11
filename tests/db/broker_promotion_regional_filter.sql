begin;
insert into public.brokers(id,slug,name,status,is_sample) values('10000000-0000-4000-8000-000000000141','region-offer-fixture','Regional Offer Fixture','active',false);
insert into public.broker_promotions(broker_id,title,description,status,is_verified,public_listing_permitted,legal_entity,eligible_regions,source_url,terms_url,checked_at,starts_at,ends_at)
select '10000000-0000-4000-8000-000000000141', title,'Isolated fixture',status,true,permit,entity,regions,'https://www.fca.org.uk/fixture-offer','https://www.fca.org.uk/fixture-terms',now()-interval '1 hour',now()-interval '2 days',now()+expiry
from (values ('Region MY only','active',true,'Entity A','Malaysia',interval '1 day'),('Region multi','active',true,'Entity B','MY; Singapore',interval '1 day'),('Region SG only','active',true,'Entity A','SG',interval '1 day'),('Region ambiguous','active',true,'Entity A','Malaysia except certain clients',interval '1 day'),('Region expired','active',true,'Entity A','MY',interval '-1 day'),('Region draft','draft',true,'Entity A','MY',interval '1 day'),('Region prohibited','active',false,'Entity A','MY',interval '1 day')) v(title,status,permit,entity,regions,expiry);
set local role anon;
do $$ declare expected text[]; begin
 select array_agg(title order by title collate "C") into expected from public.current_broker_promotions('MY',null) where broker_id='10000000-0000-4000-8000-000000000141';
 if expected is distinct from array['Region MY only','Region multi'] then raise exception 'MY result %',expected;end if;
 select array_agg(title order by title collate "C") into expected from public.current_broker_promotions('SG',null) where broker_id='10000000-0000-4000-8000-000000000141';
 if expected is distinct from array['Region SG only','Region multi'] then raise exception 'SG result %',expected;end if;
 if exists(select 1 from public.current_broker_promotions('US',null) where broker_id='10000000-0000-4000-8000-000000000141') or exists(select 1 from public.current_broker_promotions('unknown',null)) then raise exception 'ineligible or unknown region allowed';end if;
 select array_agg(title) into expected from public.current_broker_promotions('MY','Entity A') where broker_id='10000000-0000-4000-8000-000000000141';
 if expected is distinct from array['Region MY only'] then raise exception 'entity result %',expected;end if;
 if exists(select 1 from public.current_broker_promotions(null,null) where broker_id='10000000-0000-4000-8000-000000000141' and title in ('Region expired','Region draft','Region prohibited')) then raise exception 'nonpublic offer leaked';end if;
end $$;
reset role;
rollback;
select 'PASS regional filter: eligible, ineligible, unknown, multiple, entity, expired, draft, listing permission and ambiguous scope' result;
