-- Only invoked before disposable legacy snapshot. No real accounts or records.
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data,created_at,updated_at,aud,role) values
 ('10000000-0000-4000-8000-000000000201','release-legacy-member@test.local',now(),'{"full_name":"Legacy Fixture Member","terms_accepted":true,"country":"MY","profession":"trader"}','{}',now(),now(),'authenticated','authenticated'),
 ('10000000-0000-4000-8000-000000000202','release-legacy-admin@test.local',now(),'{"full_name":"Legacy Fixture Admin","terms_accepted":true,"country":"MY","profession":"other"}','{}',now(),now(),'authenticated','authenticated');
insert into public.user_roles(user_id,role_key) values('10000000-0000-4000-8000-000000000202','editor') on conflict do nothing;
insert into public.brokers(id,slug,name,is_sample) values('10000000-0000-4000-8000-000000000203','legacy-verified-fixture','Legacy isolated real-equivalent broker',false),('10000000-0000-4000-8000-000000000204','legacy-recovery-fixture','Legacy Recovery Fixture',true);
insert into public.broker_regulations(broker_id,regulator,license_number,jurisdiction,status,verification_url) values('10000000-0000-4000-8000-000000000203','Isolated regulator','LEGACY-201','Isolated jurisdiction','unverified','https://example.invalid/legacy-regulator');
insert into public.news_articles(id,slug,title,news_type,status,published_at,is_sample,noindex) values('10000000-0000-4000-8000-000000000205','legacy-release-article','Legacy isolated article','broker','published',now(),false,true);
insert into public.saved_content(user_id,content_type,content_id,title) values('10000000-0000-4000-8000-000000000201','article','10000000-0000-4000-8000-000000000205','Legacy isolated article');
insert into public.personal_watchlist(user_id,symbol) values('10000000-0000-4000-8000-000000000201','EURUSD');
insert into public.personal_trade_journal(user_id,symbol,side,opened_at,entry_price,lots,currency,notes) values('10000000-0000-4000-8000-000000000201','EURUSD','buy',now(),1.1,0.1,'USD','Legacy isolated journal');
insert into public.personal_trading_plan(user_id,account_currency,account_balance,max_risk_pct,plan) values('10000000-0000-4000-8000-000000000201','USD',100,1,'Legacy isolated plan');
insert into public.personal_alert_rules(user_id,symbol,direction,threshold) values('10000000-0000-4000-8000-000000000201','EURUSD','above',1.2);
insert into public.ib_directory_profiles(user_id,display_name,region,bio,status) values('10000000-0000-4000-8000-000000000201','Legacy fixture IB','MY','Synthetic legacy profile','pending');
insert into public.ib_programs(id,broker_id,program_kind,title,description,official_url,commission_basis,active) values('10000000-0000-4000-8000-000000000206','10000000-0000-4000-8000-000000000203','ib','Legacy fixture program','Synthetic program','https://example.invalid/legacy-ib','volume',true);
insert into public.ib_partnership_requests(user_id,program_id,message) values('10000000-0000-4000-8000-000000000201','10000000-0000-4000-8000-000000000206','Legacy isolated enquiry');

-- Two distinct real-equivalent attempts may share a timestamp; preserve multiplicity.
-- An unconfigured request and a previous-month attempt remain in historical logs
-- but are not current-month reservations. Null-user scheduled work is counted.
insert into public.ai_usage_logs(user_id,feature,provider,model,status,created_at) values
 ('10000000-0000-4000-8000-000000000201','legacy_release_fixture','fixture','fixture','success',date_trunc('month',now() at time zone 'UTC') at time zone 'UTC'),
 ('10000000-0000-4000-8000-000000000201','legacy_release_fixture','fixture','fixture','failed',date_trunc('month',now() at time zone 'UTC') at time zone 'UTC'),
 (null,'legacy_release_fixture','fixture','fixture','timeout',date_trunc('month',now() at time zone 'UTC') at time zone 'UTC'),
 ('10000000-0000-4000-8000-000000000201','legacy_release_fixture','fixture','fixture','not_configured',date_trunc('month',now() at time zone 'UTC') at time zone 'UTC'),
 ('10000000-0000-4000-8000-000000000201','legacy_release_fixture','fixture','fixture','success',(date_trunc('month',now() at time zone 'UTC') - interval '1 day') at time zone 'UTC');
