-- Actual role boundary test; rows are test-only and rolled back.
begin;
insert into public.broker_regulations(broker_id,regulator,license_number,jurisdiction,status,verification_url)
select id,'Synthetic regulator','SAMPLE-LAUNCH','Synthetic jurisdiction','unverified','https://example.invalid/' from public.brokers where slug='atlas-fx';
do $$begin
 if not exists(select 1 from public.brokers where slug='atlas-fx' and is_sample) then raise exception 'Sample fixture missing';end if;
 if not exists(select 1 from public.news_articles where is_sample) then raise exception 'News fixture missing';end if;
 if not exists(select 1 from public.banner_prompts where is_sample) or not exists(select 1 from public.video_scripts where is_sample) then raise exception 'Library fixtures missing';end if;
end$$;
set local role anon;
do $$begin
 if exists(select 1 from public.brokers where is_sample) then raise exception 'Sample broker REST exposure';end if;
 if exists(select 1 from public.news_articles where is_sample) then raise exception 'Sample article REST exposure';end if;
 if exists(select 1 from public.broker_regulations where license_number='SAMPLE-LAUNCH') then raise exception 'Sample parent licence exposure';end if;
 if exists(select 1 from public.banner_prompts_preview where is_sample) or exists(select 1 from public.video_scripts_preview where is_sample) then raise exception 'Sample preview exposure';end if;
 if not exists(select 1 from public.brokers where slug='desktop-profile-fixture') or not exists(select 1 from public.news_articles where slug='launch-isolated-article') then raise exception 'Real-equivalent fixture lost';end if;
 if not exists(select 1 from public.banner_prompts_preview where title='Isolated acceptance prompt 1') or not exists(select 1 from public.video_scripts_preview where title='Isolated acceptance script 1') then raise exception 'Published library fixture lost';end if;
end$$;
reset role;
select 'PASS direct anonymous sample and sample-parent exclusion; genuine-equivalent fixtures preserved; original sample records retained' as result;
rollback;
