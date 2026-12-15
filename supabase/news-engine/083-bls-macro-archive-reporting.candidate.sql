begin;
-- BLS archive reports: exact official document, embargo time, and unambiguous headline figures.
create or replace function fx_news_evidence.stage_bls_macro_reports(p_limit integer default 2)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare item record; robots record; doc record; ids text[]; hdr text[]; period text[]; imp text[]; exp text[]; jobs text[]; clean text; lead text; rel_date date; rel_time timestamp; verified_ts timestamptz; why text; report_title text; report_summary text; report_body text; policy text; i_val numeric; e_val numeric; checked int:=0; approved int:=0; held int:=0; remaining int;
begin
 if not exists(select 1 from fx_news_evidence.controls where singleton and publishing_enabled) or not pg_try_advisory_xact_lock(788640240) then return '{"status":"paused_or_busy"}';end if;
 select greatest(0,12-count(*)) into remaining from fx_news_evidence.auto_reporting_attempts where checked_at>=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC' and reason like 'bls_macro_%';
 remaining:=least(remaining,greatest(0,least(2,coalesce(p_limit,2))));
 if remaining=0 then return '{"status":"quota"}';end if;
 if not exists(select 1 from public.news_articles a join fx_news_evidence.source_reviews r using(source_id) where a.status='pending_review' and not a.is_sample and r.organization='US Bureau of Labor Statistics' and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.bls.gov/opub/copyright-information.htm' and a.original_url~'^https://www[.]bls[.]gov/news[.]release/archives/(ximpim|jolts)_[0-9]{8}[.]htm$' and a.original_published_at between now()-interval '30 days' and now() and not exists(select 1 from fx_news_evidence.auto_reporting_attempts t where t.article_id=a.id) and not exists(select 1 from fx_news_evidence.approved_reporting x where x.article_id=a.id)) then return '{"status":"not_due"}';end if;
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','5000');
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','3000');
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_USERAGENT','FXBrokerUpdatesBot/1.0 (+https://www.forexbrokerupdates.com/about/)');
 select * into robots from fx_calendar_transport.http_get('https://www.bls.gov/robots.txt');
 if robots.status<>200 or encode(sha256(convert_to(robots.content,'UTF8')),'hex')<>'42bec9ceaee5b4929ce2a132fff866c5d66e395195825a77996d9d59e78686df' then perform fx_calendar_transport.http_reset_curlopt();return '{"status":"robots_review_required"}';end if;
 for item in select a.id,a.title,a.original_url,a.original_published_at,r.rights_url from public.news_articles a join fx_news_evidence.source_reviews r using(source_id)
 where a.status='pending_review' and not a.is_sample and r.organization='US Bureau of Labor Statistics' and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.bls.gov/opub/copyright-information.htm' and a.original_url~'^https://www[.]bls[.]gov/news[.]release/archives/(ximpim|jolts)_[0-9]{8}[.]htm$' and a.original_published_at between now()-interval '30 days' and now() and coalesce(a.needs_review_reason,'') not like 'Potential duplicate event:%' and not exists(select 1 from fx_news_evidence.auto_reporting_attempts t where t.article_id=a.id) and not exists(select 1 from fx_news_evidence.approved_reporting x where x.article_id=a.id)
 order by a.original_published_at desc,a.id limit remaining for update of a skip locked
 loop
 checked:=checked+1;why:=null;policy:=null;
 begin
 ids:=regexp_match(item.original_url,'/(ximpim|jolts)_([0-9]{8})[.]htm$');
 select * into doc from fx_calendar_transport.http_get(item.original_url);
 if doc.status<>200 or doc.content_type not ilike '%text/html%' or octet_length(doc.content)>2000000 then why:='bls_macro_source_unavailable';
 else
 clean:=regexp_replace(regexp_replace(doc.content,'<[^>]+>',' ','g'),'[[:space:]]+',' ','g');
 lead:=substring(clean from greatest(1,strpos(clean,'Transmission of material in this release is embargoed until')) for 5000);
 hdr:=regexp_match(lead,'^Transmission of material in this release is embargoed until[[:space:]]+USDL-([0-9]{2}-[0-9]{4})[[:space:]]+([0-9]{1,2}):([0-9]{2})[[:space:]]+([ap])[.]m[.][[:space:]]+[(]ET[)][[:space:]]+[A-Za-z]+,[[:space:]]+([A-Za-z]+)[[:space:]]+([0-9]{1,2}),[[:space:]]+([0-9]{4})','i');
 if hdr is null then why:='bls_macro_release_identity';
 else
 rel_date:=to_date(ids[2],'MMDDYYYY');
 rel_time:=rel_date::timestamp+make_interval(hours=>(hdr[2]::int%12+case lower(hdr[4]) when 'p' then 12 else 0 end),mins=>hdr[3]::int);
 verified_ts:=rel_time at time zone 'America/New_York';
 if lower(to_char(rel_date,'FMMonth'))<>lower(hdr[5]) or extract(day from rel_date)<>hdr[6]::int or extract(year from rel_date)<>hdr[7]::int or hdr[2]::int not between 1 and 12 or hdr[3]::int not between 0 and 59 or verified_ts>now() or (item.original_published_at at time zone 'America/New_York')::date<>rel_date then why:='bls_macro_date_mismatch';
 elsif ids[1]='ximpim' then
 period:=regexp_match(lead,'U[.]S[.] IMPORT AND EXPORT PRICE INDEXES - ([A-Z]+) ([0-9]{4})','i');
 imp:=regexp_match(lead,'U[.]S[.] import prices (increased|advanced|rose|decreased|declined|fell) ([0-9]+[.][0-9]+) percent in ([A-Za-z]+), the U[.]S[.] Bureau of Labor Statistics reported today','i');
 exp:=regexp_match(lead,'Prices for U[.]S[.] exports (increased|advanced|rose|decreased|declined|fell) ([0-9]+[.][0-9]+) percent in ([A-Za-z]+)','i');
 if period is null or imp is null or exp is null or lower(imp[3])<>lower(period[1]) or lower(exp[3])<>lower(period[1]) or imp[2]::numeric>20 or exp[2]::numeric>20 then why:='bls_macro_ambiguous_trade_prices';
 else
 i_val:=imp[2]::numeric*case when lower(imp[1]) in ('decreased','declined','fell') then -1 else 1 end;
 e_val:=exp[2]::numeric*case when lower(exp[1]) in ('decreased','declined','fell') then -1 else 1 end;
 report_title:='US import prices '||case when i_val<0 then 'fall ' else 'rise ' end||abs(i_val)::text||'% in '||initcap(period[1]);
 report_summary:='Official BLS data for '||initcap(period[1])||' '||period[2]||' show monthly import price change of '||i_val::text||'% and export price change of '||e_val::text||'%.';
 report_body:='In its '||to_char(rel_date,'FMMonth FMDD, YYYY')||' release, the US Bureau of Labor Statistics reported that the import price index moved '||i_val::text||'% in '||initcap(period[1])||' '||period[2]||', while the export price index moved '||e_val::text||'%. These are monthly index changes, not changes in the physical volume of trade or annual consumer inflation. Import and export price changes can inform analysis of external price pressures, but this release alone does not establish a currency or gold price reaction. The figures are historical and subject to the agency''s revision policy. Source: US Bureau of Labor Statistics, release USDL-'||hdr[1]||', '||item.original_url||'. Public-domain statistical material; original editorial report.';
 policy:='bls_macro_trade_prices_v1';
 end if;
 else
 period:=regexp_match(lead,'JOB OPENINGS AND LABOR TURNOVER - ([A-Z]+) ([0-9]{4})','i');
 jobs:=regexp_match(lead,'The number of job openings (was little changed|was unchanged|increased|decreased|rose|fell) (at|to) ([0-9]+[.][0-9]+) million in ([A-Za-z]+), the U[.]S[.] Bureau of Labor Statistics reported today','i');
 if period is null or jobs is null or lower(jobs[4])<>lower(period[1]) or jobs[3]::numeric not between 0.1 and 30 then why:='bls_macro_ambiguous_jolts';
 else
 report_title:='US job openings total '||jobs[3]||' million in '||initcap(period[1]);
 report_summary:='The Bureau of Labor Statistics reported '||jobs[3]||' million vacancies in '||initcap(period[1])||' '||period[2]||'.';
 report_body:='The US Bureau of Labor Statistics published its Job Openings and Labor Turnover Survey on '||to_char(rel_date,'FMMonth FMDD, YYYY')||'. The agency reported approximately '||jobs[3]||' million job openings for '||initcap(period[1])||' '||period[2]||'. Vacancies measure unfilled positions, rather than the change in payroll employment or the number of unemployed people. This is a historical statistical observation and does not establish a current market reaction or a monetary policy decision. Source: US Bureau of Labor Statistics, release USDL-'||hdr[1]||', '||item.original_url||'. Original editorial report based on public-domain statistics.';
 policy:='bls_macro_jolts_v1';
 end if;
 end if;
 if why is null and policy is not null then
 -- Correct only a documented, independently parsed release time, never the observation or ingestion time.
 update public.news_articles set original_published_at=verified_ts where id=item.id and status='pending_review';
 insert into fx_news_evidence.approved_reporting(article_id,title,summary,body,evidence_url,rights_url,approval_policy,evidence_hash,evidence_checked_at) values(item.id,report_title,report_summary,report_body,item.original_url,item.rights_url,policy,encode(sha256(convert_to(doc.content,'UTF8')),'hex'),now()) on conflict(article_id) do nothing;
 if found then approved:=approved+1;else why:='bls_macro_already_approved';end if;
 end if;
 end if;
 end if;
 exception when others then why:='bls_macro_verification_error';end;
 insert into fx_news_evidence.auto_reporting_attempts(article_id,state,reason) values(item.id,case when why is null and policy is not null then 'approved' else 'review' end,coalesce(why,policy,'bls_macro_review')) on conflict(article_id) do nothing;
 if why is not null then held:=held+1;end if;
 end loop;
 perform fx_calendar_transport.http_reset_curlopt();
 return jsonb_build_object('checked',checked,'approved',approved,'held',held);
exception when others then perform fx_calendar_transport.http_reset_curlopt();return jsonb_build_object('status','verification_failed','sqlstate',SQLSTATE);
end $fn$;
revoke all on function fx_news_evidence.stage_bls_macro_reports(integer) from public,anon,authenticated,service_role;
commit;