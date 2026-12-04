begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000101','promo-member@example.invalid',now(),'{"full_name":"Promotion Member Fixture"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000102','promo-staff@example.invalid',now(),'{"full_name":"Promotion Staff Fixture"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000103','promo-admin@example.invalid',now(),'{"full_name":"Promotion Admin Fixture"}','{}',now(),now(),'authenticated','authenticated');
insert into public.user_roles(user_id,role_key) values ('10000000-0000-4000-8000-000000000102','analytics_viewer'),('10000000-0000-4000-8000-000000000103','administrator') on conflict do nothing;
insert into public.brokers(id,slug,name,status,is_sample) values('10000000-0000-4000-8000-000000000104','promo-boundary-fixture','Promotion Boundary Fixture','active',false);
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000101',true);
do $$ begin
 begin insert into public.broker_promotions(broker_id,title,status) values('10000000-0000-4000-8000-000000000104','Fixture unauthorized member','draft');raise exception 'member can create promotion';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000102',true);
do $$ begin
 if not public.is_staff() or public.has_permission('brokers.manage') then raise exception 'fixture staff role incorrect';end if;
 begin insert into public.broker_promotions(broker_id,title,status) values('10000000-0000-4000-8000-000000000104','Fixture unauthorized staff','draft');raise exception 'unpermitted staff can create promotion';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000103',true);
insert into public.broker_promotions(id,broker_id,title,status) values('10000000-0000-4000-8000-000000000105','10000000-0000-4000-8000-000000000104','Fixture permitted admin','draft');
update public.broker_promotions set status='archived' where id='10000000-0000-4000-8000-000000000105';
do $$ begin
 if not exists(select 1 from public.broker_promotions where id='10000000-0000-4000-8000-000000000105' and status='archived') then raise exception 'archive denied';end if;
 begin delete from public.broker_promotions where id='10000000-0000-4000-8000-000000000105';raise exception 'archive evidence can be deleted';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000102',true);
do $$ begin if exists(select 1 from public.broker_promotions where id='10000000-0000-4000-8000-000000000105') then raise exception 'private archive exposed';end if;end $$;
reset role;
rollback;
select 'PASS member and unauthorized staff denial, permitted admin archive, direct delete denied' result;
