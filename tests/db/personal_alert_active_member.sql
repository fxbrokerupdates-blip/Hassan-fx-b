begin;
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000091','alert-boundary-a@example.invalid',now(),'{"full_name":"Alert Boundary A"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000092','alert-boundary-b@example.invalid',null,'{"full_name":"Alert Boundary B"}','{}',now(),now(),'authenticated','authenticated');
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000091',true);
insert into public.personal_alert_rules(symbol,direction,threshold,user_id) values('EURUSD','above',2,auth.uid());
insert into public.economic_alert_preferences(user_id) values(auth.uid());
do $$ begin
 if (select count(*) from public.personal_alert_rules)<>1 or (select count(*) from public.economic_alert_preferences)<>1 then raise exception 'active owner refused';end if;
end $$;
reset role;
insert into public.price_alert_history(rule_id,user_id,revision,symbol,direction,threshold,price,observed_at,provider)
 select id,user_id,rule_revision,symbol,direction,threshold,3,now(),'isolated_fixture' from public.personal_alert_rules where user_id='10000000-0000-4000-8000-000000000091';
set local role authenticated;
do $$ begin if (select count(*) from public.price_alert_history)<>1 then raise exception 'active owner history denied';end if;end $$;
reset role;
update public.profiles set status='suspended' where id='10000000-0000-4000-8000-000000000091';
set local role authenticated;
do $$ begin
 if exists(select 1 from public.personal_alert_rules) or exists(select 1 from public.economic_alert_preferences) or exists(select 1 from public.price_alert_history) then raise exception 'suspended alert access';end if;
 begin insert into public.personal_alert_rules(symbol,direction,threshold,user_id) values('EURUSD','above',4,auth.uid());raise exception 'suspended insert accepted';exception when insufficient_privilege then null;end;
 update public.personal_alert_rules set threshold=4;
 if found then raise exception 'suspended mutation accepted';end if;
 delete from public.economic_alert_preferences;
 if found then raise exception 'suspended delete accepted';end if;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000092',true);
do $$ begin
 begin insert into public.personal_alert_rules(symbol,direction,threshold,user_id) values('EURUSD','above',4,auth.uid());raise exception 'unverified insert accepted';exception when insufficient_privilege then null;end;
 begin insert into public.economic_alert_preferences(user_id) values(auth.uid());raise exception 'unverified preference accepted';exception when insufficient_privilege then null;end;
end $$;
reset role;
rollback;
select 'PASS active owner and history access, suspended and unverified REST-role boundaries' result;