begin;
-- PPI archive coverage with original official release-time validation.
alter table fx_news_evidence.bls_release_observations drop constraint bls_release_observations_endpoint_check,drop constraint bls_release_observations_original_url_check;
alter table fx_news_evidence.bls_release_observations add constraint bls_release_observations_endpoint_check check(endpoint in ('https://www.bls.gov/feed/cpi.rss','https://www.bls.gov/feed/empsit.rss','https://www.bls.gov/feed/ximpim.rss','https://www.bls.gov/feed/jolts.rss','https://www.bls.gov/feed/ppi.rss')),add constraint bls_release_observations_original_url_check check(original_url~'^https://www[.]bls[.]gov/news[.]release/archives/(cpi|empsit|ximpim|jolts|ppi)_[0-9]{8}[.]htm$');
insert into fx_news_evidence.rapid_source_policies(endpoint,organization,rights_url,article_pattern,title_pattern,high_pattern,currency,topic,attribution,enabled)
select f.endpoint,f.organization,f.rights_url,f.article_pattern,f.title_pattern,'^PPI for final demand','USD','economic','U.S. Bureau of Labor Statistics',true
from fx_news_evidence.feed_policies f join fx_news_evidence.edge_sources e using(endpoint) join fx_news_evidence.source_reviews r using(source_id)
where f.endpoint='https://www.bls.gov/feed/ppi.rss' and f.active and e.approved and e.last_success is not null and r.commercial_use_approved and r.rights_url='https://www.bls.gov/opub/copyright-information.htm' and r.organization=f.organization and (r.verification_status='verified' or (r.verification_status='unavailable' and e.last_status='No current valid feed items'))
on conflict(endpoint) do nothing;
insert into fx_news_evidence.polling_tiers(endpoint,tier,interval_seconds,permission_evidence)
select endpoint,'low',1800,'https://www.bls.gov/feed/ — official RSS; 30-minute interval; preserve cooldown'
from fx_news_evidence.rapid_source_policies where endpoint='https://www.bls.gov/feed/ppi.rss' and enabled on conflict(endpoint) do nothing;
-- Explicit schedule evidence for the next two events; independent archive
-- verification still determines the actual release time. Never seed a headline.
create table fx_news_evidence.bls_scheduled_release_gates(
 original_url text primary key,
 scheduled_at timestamptz not null,
 schedule_url text not null check(schedule_url='https://www.bls.gov/schedule/2026/12_sched_list.htm'),
 reviewed_at timestamptz not null default now(),
 check(original_url~'^https://www[.]bls[.]gov/news[.]release/archives/(ppi|ximpim)_[0-9]{8}[.]htm$')
);
alter table fx_news_evidence.bls_scheduled_release_gates enable row level security;
revoke all on fx_news_evidence.bls_scheduled_release_gates from public,anon,authenticated,service_role;
grant select on fx_news_evidence.bls_scheduled_release_gates to service_role;
insert into fx_news_evidence.bls_scheduled_release_gates(original_url,scheduled_at,schedule_url) values
('https://www.bls.gov/news.release/archives/ppi_12152026.htm','2026-12-15 13:30:00+00','https://www.bls.gov/schedule/2026/12_sched_list.htm'),
('https://www.bls.gov/news.release/archives/ximpim_12172026.htm','2026-12-17 13:30:00+00','https://www.bls.gov/schedule/2026/12_sched_list.htm');
do $gate$
declare s text;
old_case text:=$c$elsif ids[1]='cpi' then$c$;
new_case text:=$c$elsif ids[1]='ppi' then
 period:=regexp_match(lead,'PRODUCER PRICE INDEXES - ([A-Z]+) ([0-9]{4})','i');
 imp:=regexp_match(lead,'The Producer Price Index for final demand (increased|decreased|rose|fell|advanced|declined) ([0-9]+[.][0-9]+) percent in ([A-Za-z]+), seasonally adjusted, the U[.]S[.] Bureau of Labor Statistics reported today','i');
 exp:=regexp_match(lead,'On an unadjusted basis, the index for final demand (increased|decreased|rose|fell|advanced|declined) ([0-9]+[.][0-9]+) percent for the 12 months ended in ([A-Za-z]+)','i');
 if period is null or imp is null or exp is null or lower(imp[3])<>lower(period[1]) or lower(exp[3])<>lower(period[1]) or imp[2]::numeric>20 or exp[2]::numeric>50 then why:='bls_macro_ambiguous_ppi';
 else
 i_val:=imp[2]::numeric*case when lower(imp[1]) in ('decreased','fell','declined') then -1 else 1 end;
 e_val:=exp[2]::numeric*case when lower(exp[1]) in ('decreased','fell','declined') then -1 else 1 end;
 report_title:='US producer prices: '||i_val::text||'% monthly change in '||initcap(period[1]);
 report_summary:='Official BLS final-demand PPI changed '||i_val::text||'% month on month (seasonally adjusted) and '||e_val::text||'% year on year (unadjusted) in '||initcap(period[1])||' '||period[2]||'.';
 report_body:='On '||to_char(rel_date,'FMMonth FMDD, YYYY')||', the US Bureau of Labor Statistics released the Producer Price Index for final demand. The index moved '||i_val::text||'% from the previous month, seasonally adjusted, and '||e_val::text||'% over 12 months, unadjusted. Producer price measures describe changes in prices received by producers; they are distinct from consumer inflation and do not establish a current dollar or gold market reaction. These figures are subject to the agency''s revision policy. Source: US Bureau of Labor Statistics, release USDL-'||hdr[1]||', '||item.original_url||'. Original editorial reporting based on public-domain statistics.';
 policy:='bls_macro_ppi_v1';
 end if;
 elsif ids[1]='cpi' then$c$;
begin
 s:=pg_get_functiondef('fx_news_evidence.stage_bls_macro_reports(integer)'::regprocedure);
 if strpos(s,old_case)=0 or strpos(s,'(ximpim|jolts|cpi|empsit)')=0 then raise exception 'PPI parser checkpoint changed';end if;
 s:=replace(s,'(ximpim|jolts|cpi|empsit)','(ximpim|jolts|cpi|empsit|ppi)');
 s:=replace(s,'USDL-([0-9]{2}-[0-9]{4})','USDL[- ]([0-9]{2}-[0-9]{4})');
 s:=replace(s,old_case,new_case);
 s:=replace(s,'ids[1] in (''cpi'',''empsit'')','ids[1] in (''cpi'',''empsit'',''ppi'')');
 execute s;
 s:=pg_get_functiondef('public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)'::regprocedure);
 if strpos(s,'''https://www.bls.gov/feed/jolts.rss'')')=0 then raise exception 'BLS observation checkpoint changed';end if;
 s:=replace(s,'''https://www.bls.gov/feed/jolts.rss'')','''https://www.bls.gov/feed/jolts.rss'',''https://www.bls.gov/feed/ppi.rss'')');
 -- Prevent a scheduled pre-embargo feed observation from consuming the
 -- first post-release slot. Do not change the source's timestamps.
 s:=replace(s,'-- BLS feed timestamps can precede the official embargo.','if e.host=''www.bls.gov'' and exists(select 1 from fx_news_evidence.bls_scheduled_release_gates g where g.original_url=url and g.scheduled_at>received_at) then continue;end if;'||chr(10)||' -- BLS feed timestamps can precede the official embargo.');
 s:=replace(s,'and sr.verification_status=''verified'' and sr.rights_url=rp.rights_url) then','and (sr.verification_status=''verified'' or (sr.verification_status=''unavailable'' and e.last_status=''No current valid feed items'' and e.last_success is not null)) and sr.rights_url=rp.rights_url) then');
 execute s;
end $gate$;
commit;