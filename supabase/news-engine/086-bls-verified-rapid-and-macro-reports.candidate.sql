begin;
-- Extend the already-verified BLS parser to CPI and payrolls, using two observed
-- official embargo header forms. Public rapid output requires a genuine
-- post-review collection observation plus independent document verification.
do $gate$
declare s text;
old_ids text:='(ximpim|jolts)';
old_hdr text:=$h$hdr:=regexp_match(lead,'^Transmission of material in this release is embargoed until[[:space:]]+USDL-([0-9]{2}-[0-9]{4})[[:space:]]+([0-9]{1,2}):([0-9]{2})[[:space:]]+([ap])[.]m[.][[:space:]]+[(]ET[)][[:space:]]+[A-Za-z]+,[[:space:]]+([A-Za-z]+)[[:space:]]+([0-9]{1,2}),[[:space:]]+([0-9]{4})','i');$h$;
new_hdr text:=$h$hdr:=regexp_match(lead,'^Transmission of material in this (?:news )?release is embargoed until[[:space:]]+USDL-([0-9]{2}-[0-9]{4})[[:space:]]+([0-9]{1,2}):([0-9]{2})[[:space:]]+([ap])[.]m[.][[:space:]]+[(]ET[)][[:space:]]+[A-Za-z]+,[[:space:]]+([A-Za-z]+)[[:space:]]+([0-9]{1,2}),[[:space:]]+([0-9]{4})','i');
 if hdr is null then
  hdr_alt:=regexp_match(lead,'^Transmission of material in this (?:news )?release is embargoed until[[:space:]]+([0-9]{1,2}):([0-9]{2})[[:space:]]+([ap])[.]m[.][[:space:]]+[(]ET[)][[:space:]]+[A-Za-z]+,[[:space:]]+([A-Za-z]+)[[:space:]]+([0-9]{1,2}),[[:space:]]+([0-9]{4})[[:space:]]+USDL-([0-9]{2}-[0-9]{4})','i');
  if hdr_alt is not null then hdr:=array[hdr_alt[7],hdr_alt[1],hdr_alt[2],hdr_alt[3],hdr_alt[4],hdr_alt[5],hdr_alt[6]];end if;
 end if;$h$;
old_case text:=$c$else
 period:=regexp_match(lead,'JOB OPENINGS AND LABOR TURNOVER$c$;
new_case text:=$c$elsif ids[1]='cpi' then
 period:=regexp_match(lead,'CONSUMER PRICE INDEX - ([A-Z]+) ([0-9]{4})','i');
 imp:=regexp_match(lead,'The Consumer Price Index for All Urban Consumers [(]CPI-U[)] (increased|decreased|rose|fell) ([0-9]+[.][0-9]+) percent on a seasonally adjusted basis in ([A-Za-z]+)','i');
 exp:=regexp_match(lead,'Over the last 12 months, the all items index (increased|decreased|rose|fell) ([0-9]+[.][0-9]+) percent before seasonal adjustment','i');
 if period is null or imp is null or exp is null or lower(imp[3])<>lower(period[1]) or imp[2]::numeric>20 or exp[2]::numeric>50 then why:='bls_macro_ambiguous_cpi';
 else
 i_val:=imp[2]::numeric*case when lower(imp[1]) in ('decreased','fell') then -1 else 1 end;
 e_val:=exp[2]::numeric*case when lower(exp[1]) in ('decreased','fell') then -1 else 1 end;
 report_title:='US consumer price index: '||e_val::text||'% annual change in '||initcap(period[1]);
 report_summary:='The BLS reported a monthly CPI change of '||i_val::text||'% (seasonally adjusted) and a 12-month change of '||e_val::text||'% (unadjusted) for '||initcap(period[1])||' '||period[2]||'.';
 report_body:='The US Bureau of Labor Statistics released consumer price statistics on '||to_char(rel_date,'FMMonth FMDD, YYYY')||'. The all-items CPI-U changed '||i_val::text||'% from the previous month on a seasonally adjusted basis and '||e_val::text||'% over 12 months before seasonal adjustment. The two comparison periods and adjustment methods are different; neither is a direct market-price forecast. These figures are historical observations, not a claim about an interest-rate decision or a dollar or gold price reaction. Source: US Bureau of Labor Statistics, release USDL-'||hdr[1]||', '||item.original_url||'. Original editorial report based on public-domain statistics.';
 policy:='bls_macro_cpi_v1';
 end if;
 elsif ids[1]='empsit' then
 period:=regexp_match(lead,'THE EMPLOYMENT SITUATION - ([A-Z]+) ([0-9]{4})','i');
 imp:=regexp_match(lead,'Total nonfarm payroll employment (?:was essentially unchanged|changed little) in ([A-Za-z]+) [(]([+-]?[0-9,]+)[)], and the unemployment rate (?:changed little|was unchanged|was) at ([0-9]+[.][0-9]+) percent','i');
 if imp is null then
  jobs:=regexp_match(lead,'Total nonfarm payroll employment (increased|decreased|rose|fell|declined) by ([0-9,]+) in ([A-Za-z]+), and the unemployment rate (?:changed little|was unchanged|was) at ([0-9]+[.][0-9]+) percent','i');
  if jobs is not null then imp:=array[jobs[3],case when lower(jobs[1]) in ('decreased','fell','declined') then '-' else '+' end||jobs[2],jobs[4]];end if;
 end if;
 if period is null or imp is null or lower(imp[1])<>lower(period[1]) or abs(replace(imp[2],',','')::numeric)>2000000 or imp[3]::numeric not between 0 and 50 then why:='bls_macro_ambiguous_payroll';
 else
 i_val:=replace(imp[2],',','')::numeric;e_val:=imp[3]::numeric;
 report_title:='US payroll change '||i_val::text||'; unemployment '||e_val::text||'% in '||initcap(period[1]);
 report_summary:='The BLS reported a nonfarm payroll change of '||i_val::text||' and an unemployment rate of '||e_val::text||'% for '||initcap(period[1])||' '||period[2]||'.';
 report_body:='The US Bureau of Labor Statistics published its Employment Situation release on '||to_char(rel_date,'FMMonth FMDD, YYYY')||'. Nonfarm payroll employment changed by '||i_val::text||' during '||initcap(period[1])||' '||period[2]||'. The unemployment rate was '||e_val::text||'%. Payroll employment is measured in the establishment survey, while unemployment is measured in the household survey. These historical observations may be revised and do not establish a current market reaction or a monetary policy decision. Source: US Bureau of Labor Statistics, release USDL-'||hdr[1]||', '||item.original_url||'. Original editorial report based on public-domain statistics.';
 policy:='bls_macro_payroll_v1';
 end if;
 else
 period:=regexp_match(lead,'JOB OPENINGS AND LABOR TURNOVER$c$;
old_insert text:='if found then approved:=approved+1;else why:=''bls_macro_already_approved'';end if;';
new_insert text:=$i$if found then
 approved:=approved+1;
 -- Historical/backfilled articles never enter the rapid queue. Require a
 -- previously successful poll before release, exact approved feed and
 -- real first collection after the verified embargo. No synthetic times.
 insert into public.news_live_headlines(source_id,slug,title,source_name,original_url,original_published_at,received_at,evidence_checked_at,published_at,market_impact,currency,topic,is_reobserved,evidence_sha256,source_fetch_completed_at)
 select o.source_id,'official-'||left(encode(sha256(convert_to(o.original_url,'UTF8')),'hex'),32),report_title,rp.attribution,o.original_url,verified_ts,o.received_at,clock_timestamp(),clock_timestamp(),case when ids[1] in ('cpi','empsit') then 'high' else 'medium' end,rp.currency,rp.topic,false,encode(sha256(convert_to(doc.content,'UTF8')),'hex'),o.fetch_completed_at
 from fx_news_evidence.bls_release_observations o join fx_news_evidence.rapid_source_policies rp using(endpoint)
 join fx_news_evidence.source_reviews sr using(source_id)
 join fx_news_evidence.edge_sources es using(source_id)
 where o.original_url=item.original_url and o.source_id=(select source_id from public.news_articles where id=item.id)
 and rp.enabled and es.approved and es.endpoint=o.endpoint and sr.commercial_use_approved and sr.verification_status='verified' and sr.organization=rp.organization and sr.rights_url=rp.rights_url
 and o.original_url~rp.article_pattern and o.feed_title~*rp.title_pattern
 and o.previous_success_at<verified_ts and verified_ts>=rp.reviewed_at
 and o.fetch_completed_at>=verified_ts and o.received_at>=o.fetch_completed_at
 and o.received_at<=verified_ts+interval '1 hour' and clock_timestamp()<=verified_ts+interval '1 hour'
 on conflict(original_url) do nothing;
 else why:='bls_macro_already_approved';end if;$i$;
begin
 s:=pg_get_functiondef('fx_news_evidence.stage_bls_macro_reports(integer)'::regprocedure);
 if strpos(s,old_hdr)=0 or strpos(s,old_case)=0 or strpos(s,old_insert)=0 then raise exception 'BLS reporting checkpoint changed';end if;
 s:=replace(s,old_ids,'(ximpim|jolts|cpi|empsit)');
 s:=replace(s,'hdr text[];','hdr text[];hdr_alt text[];');
 s:=replace(s,'strpos(clean,''Transmission of material in this release is embargoed until'')','strpos(clean,''Transmission of material in this'')');
 s:=replace(s,old_hdr,new_hdr);
 s:=replace(s,old_case,new_case);
 s:=replace(s,old_insert,new_insert);
 execute s;
 -- Collector should not need read privilege on the private observation table.
 s:=pg_get_functiondef('public.news_engine_edge_finish_v2(uuid,uuid,text,integer,text,timestamptz)'::regprocedure);
 s:=replace(s,'encode(sha256(convert_to(p_xml,''UTF8'')),''hex'')) on conflict(original_url) do nothing;','encode(sha256(convert_to(p_xml,''UTF8'')),''hex'')) on conflict do nothing;');
 execute s;
end $gate$;
commit;