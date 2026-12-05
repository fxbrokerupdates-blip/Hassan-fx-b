-- Real SQL role checks. Synthetic accounts and records are rolled back.
begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000031','ib-boundary-active@example.invalid',now(),'{"full_name":"IB Active Fixture"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000032','ib-boundary-inactive@example.invalid',null,'{"full_name":"IB Unverified Fixture"}','{}',now(),now(),'authenticated','authenticated');
insert into public.brokers(id,slug,name,status,is_sample) values ('10000000-0000-4000-8000-000000000033','ib-boundary-test-fixture','IB Boundary Fixture','active',false);
insert into public.ib_programs(id,broker_id,program_kind,title,description,official_url,commission_basis,active) values ('10000000-0000-4000-8000-000000000034','10000000-0000-4000-8000-000000000033','ib','IB Boundary Fixture','Synthetic test','https://example.invalid/ib','volume',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000032',true);
do $test$ begin
 begin
 insert into public.ib_partnership_requests(program_id,message) values ('10000000-0000-4000-8000-000000000034','Synthetic enquiry only');
 raise exception 'Unverified applicant accepted';
 exception when insufficient_privilege then null;end;
 begin
 insert into public.ib_directory_profiles(display_name,region,bio) values ('IB Unverified Fixture','Fixture','Synthetic');
 raise exception 'Unverified directory application accepted';
 exception when insufficient_privilege then null;end;
end $test$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000031',true);
insert into public.ib_directory_profiles(display_name,region,bio) values ('IB Active Fixture','Fixture','Synthetic');
insert into public.ib_partnership_requests(program_id,message) values ('10000000-0000-4000-8000-000000000034','Synthetic enquiry only');
do $test$ begin
 if (select count(*) from public.ib_partnership_requests where user_id=auth.uid())<>1 then raise exception 'Active verified applicant not accepted';end if;
 if has_column_privilege('authenticated','public.ib_partnership_requests','message','UPDATE') then raise exception 'Enquiry message mutation exposed';end if;
 begin
 update public.ib_partnership_requests set message='Tampered message' where user_id=auth.uid();
 raise exception 'Enquiry content mutation accepted';
 exception when insufficient_privilege then null;end;
end $test$;
reset role;
update public.ib_directory_profiles set status='approved' where user_id='10000000-0000-4000-8000-000000000031';
set local role anon;
do $test$ begin
 if (select count(*) from public.ib_directory_public where display_name='IB Active Fixture')<>1 then raise exception 'Safe public listing unavailable';end if;
 begin
 perform display_name from public.ib_directory_profiles;
 raise exception 'Legacy anonymous base table exposed';
 exception when insufficient_privilege then null;end;
end $test$;
reset role;
update public.profiles set status='suspended' where id='10000000-0000-4000-8000-000000000031';
set local role anon;
do $test$ begin
 if exists(select 1 from public.ib_directory_public where display_name='IB Active Fixture') then raise exception 'Suspended public listing exposed';end if;
end $test$;
reset role;
rollback;
select 'PASS direct IB API eligibility, immutable enquiry content, public projection and suspended suppression';
