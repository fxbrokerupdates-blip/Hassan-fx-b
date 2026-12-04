-- Synthetic records, isolated database only; all writes rolled back.
begin;
do $test$
declare b uuid; dup boolean:=false;
begin
 select id into strict b from public.brokers where status='active' and not is_sample order by id limit 1;
 insert into public.broker_promotions(broker_id,title,legal_entity,eligible_regions,starts_at,ends_at,status)
 values(b,'Isolated promotion fixture','Fixture Entity','Fixture Region','2000-01-01','2000-02-01','draft');
 begin
 insert into public.broker_promotions(broker_id,title,legal_entity,eligible_regions,starts_at,ends_at,status)
 values(b,' ISOLATED   promotion fixture ','fixture entity','fixture region','2000-01-01','2000-02-01','active');
 exception when unique_violation then dup:=true; end;
 if not dup then raise exception 'normalized duplicate accepted'; end if;
 insert into public.broker_promotions(broker_id,title,legal_entity,eligible_regions,starts_at,ends_at,status) values
 (b,'Isolated promotion fixture','Other Entity','Fixture Region','2000-01-01','2000-02-01','draft'),
 (b,'Isolated promotion fixture','Fixture Entity','Other Region','2000-01-01','2000-02-01','draft'),
 (b,'Isolated promotion fixture','Fixture Entity','Fixture Region','2000-02-01','2000-03-01','draft'),
 (b,'Isolated promotion fixture','Fixture Entity','Fixture Region','2000-01-01','2000-02-01','archived');
 insert into public.broker_promotions(broker_id,title,status) values (b,'Isolated incomplete offer','draft');
 dup:=false;
 begin insert into public.broker_promotions(broker_id,title,status) values (b,'ISOLATED incomplete offer','draft'); exception when unique_violation then dup:=true; end;
 if not dup then raise exception 'duplicate incomplete draft accepted'; end if;
 dup:=false;
 begin update public.broker_promotions set status='active' where broker_id=b and title='Isolated promotion fixture' and status='archived'; exception when unique_violation then dup:=true; end;
 if not dup then raise exception 'duplicate activation accepted'; end if;
end $test$;
select 'PASS normalized duplicate insert, null draft, activation, entity, region and period separation' as result;
rollback;
