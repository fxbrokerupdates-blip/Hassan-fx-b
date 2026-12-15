\set ON_ERROR_STOP on
-- Disposable isolated test: no real credentials or records.
create role authenticated nologin; create role anon nologin;
create schema auth; grant usage on schema auth to authenticated,anon;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table public.profiles(id uuid primary key, full_name text, status text, email text);
alter table public.profiles enable row level security;
grant select(id,full_name,status) on public.profiles to authenticated;
create policy profiles_self on public.profiles for all to authenticated using(id=auth.uid()) with check(id=auth.uid());
create table public.brokers(id uuid primary key,status text,is_sample boolean);
grant select on public.brokers to authenticated;
create table public.favourite_brokers(user_id uuid,broker_id uuid,notify boolean default false,primary key(user_id,broker_id));
alter table public.favourite_brokers enable row level security;
create policy favourites_own on public.favourite_brokers for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
insert into public.profiles values ('10000000-0000-4000-8000-000000000001','Alice','active','a@example.invalid'),('10000000-0000-4000-8000-000000000002','Bob','active','b@example.invalid'),('10000000-0000-4000-8000-000000000003','Suspended','suspended','s@example.invalid');
insert into public.brokers values ('20000000-0000-4000-8000-000000000001','active',false),('20000000-0000-4000-8000-000000000002','archived',false),('20000000-0000-4000-8000-000000000003','active',false);
insert into public.favourite_brokers values ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001',false);
\ir ../../supabase/security-review/assignment-002-member-grants.candidate.sql
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
do $$begin
 update public.profiles set full_name='Updated' where id=auth.uid();
 if not found then raise exception 'Own profile update denied';end if;
 update public.profiles set full_name='Wrong' where id='10000000-0000-4000-8000-000000000002';
 if found then raise exception 'Cross-account profile update';end if;
 begin update public.profiles set status='active' where id=auth.uid();raise exception 'Protected profile column writable';exception when insufficient_privilege then null;end;
 if exists(select broker_id from public.favourite_brokers where user_id<>auth.uid()) then raise exception 'Cross-account favourites readable';end if;
 insert into public.favourite_brokers(user_id,broker_id) values(auth.uid(),'20000000-0000-4000-8000-000000000001');
 if (select count(broker_id) from public.favourite_brokers)<>1 then raise exception 'Own favourite absent';end if;
 begin insert into public.favourite_brokers(user_id,broker_id) values(auth.uid(),'20000000-0000-4000-8000-000000000002');raise exception 'Archived broker allowed';exception when insufficient_privilege then null;end;
 begin insert into public.favourite_brokers(user_id,broker_id) values('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000003');raise exception 'Cross-user favourite allowed';exception when insufficient_privilege then null;end;
 delete from public.favourite_brokers where user_id=auth.uid();if not found then raise exception 'Own favourite delete denied';end if;
end$$;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',true);
do $$begin
 begin insert into public.favourite_brokers(user_id,broker_id) values(auth.uid(),'20000000-0000-4000-8000-000000000001');raise exception 'Suspended member write accepted';exception when insufficient_privilege then null;end;
end$$;
reset role;
do $$begin
 if (select full_name from public.profiles where id='10000000-0000-4000-8000-000000000001') is distinct from 'Updated' then raise exception 'Profile update not persisted';end if;
 if (select count(*) from public.favourite_brokers)<>1 then raise exception 'Unexpected fixture mutation';end if;
end$$;
rollback;
select 'PASS real PostgreSQL fixture: profile column grants, member isolation, favourite CRUD, archived and suspended rejection';
