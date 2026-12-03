-- Isolated role boundary and identity tests; all synthetic rows rolled back.
begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000071','broker-profile-member@example.invalid',now(),'{"full_name":"Broker Profile Member Fixture"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000072','broker-profile-admin@example.invalid',now(),'{"full_name":"Broker Profile Admin Fixture"}','{}',now(),now(),'authenticated','authenticated');
insert into public.user_roles(user_id,role_key) values ('10000000-0000-4000-8000-000000000072','administrator') on conflict do nothing;
insert into public.brokers(id,slug,name,status,is_sample) values ('10000000-0000-4000-8000-000000000073','broker-profile-boundary-fixture','Profile Boundary Fixture','active',false);
do $test$ begin
 begin insert into public.brokers(slug,name) values ('broker-profile-boundary-fixture','Duplicate Fixture'); raise exception 'Duplicate slug accepted'; exception when unique_violation then null; end;
end $test$;
set local role anon;
do $test$ declare changed integer; begin
 begin update public.brokers set profile_facts='[]' where slug='broker-profile-boundary-fixture'; get diagnostics changed=row_count; if changed<>0 then raise exception 'Anonymous mutation accepted'; end if; exception when insufficient_privilege then null; end;
end $test$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000071',true);
do $test$ declare changed integer; begin
 update public.brokers set name='Tampered' where slug='broker-profile-boundary-fixture';
 get diagnostics changed=row_count;
 if changed<>0 then raise exception 'Member mutation accepted';end if;
end $test$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000072',true);
do $test$ declare changed integer; begin
 update public.brokers set profile_facts='[{"category":"account","field":"Account","value":"Fixture only","entity":"Fixture Entity","jurisdiction":"Fixture Region","account":"Fixture","source":"https://www.icmarkets.eu/en/trading-accounts/overview","checkedOn":"2026-12-03","status":"unverified","restrictions":"Synthetic only"}]' where slug='broker-profile-boundary-fixture';
 get diagnostics changed=row_count;
 if changed<>1 then raise exception 'Authorized administrator unable to update';end if;
 begin update public.brokers set profile_facts='[{"private_note":"must not publish"}]' where slug='broker-profile-boundary-fixture'; raise exception 'Invalid public fact accepted'; exception when check_violation then null; end;
 update public.brokers set status='archived' where slug='broker-profile-boundary-fixture';
end $test$;
reset role;
select set_config('request.jwt.claim.sub','',true);
set local role anon;
do $test$ begin if auth.uid() is not null then raise exception 'Anonymous fixture retained authenticated subject';end if; if exists(select 1 from public.brokers where slug='broker-profile-boundary-fixture') then raise exception 'Archived profile exposed';end if;end $test$;
reset role;
rollback;
select 'PASS broker profile direct API write boundary, shape validation, identity and archived visibility';
