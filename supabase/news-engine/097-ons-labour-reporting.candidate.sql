begin;
-- Reuse the same ONS job, hash, lease, retry and publication pathway for labour.
alter table fx_news_evidence.ons_document_jobs drop constraint ons_document_jobs_kind_check,drop constraint ons_document_jobs_bulletin_url_check;
alter table fx_news_evidence.ons_document_jobs add constraint ons_document_jobs_kind_check check(kind in ('gdp','production','trade','labour')),add constraint ons_document_jobs_bulletin_url_check check(bulletin_url ~ '^https://www[.]ons[.]gov[.]uk/(economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk|economy/economicoutputandproductivity/output/bulletins/indexofproduction|economy/nationalaccounts/balanceofpayments/bulletins/uktrade|employmentandlabourmarket/peopleinwork/employmentandemployeetypes/bulletins/uklabourmarket)/[a-z]+[0-9]{4}$');
do $patch$
declare s text; marker text;
begin
 s:=pg_get_functiondef('fx_news_evidence.parse_ons_bulletin(text,text,text,integer,date,text)'::regprocedure);
 marker:='when ''trade'' then ''economy/nationalaccounts/balanceofpayments/bulletins/uktrade/'' end';
 if strpos(s,marker)=0 then raise exception 'ONS parser checkpoint changed';end if;
 s:=replace(s,marker,'when ''trade'' then ''economy/nationalaccounts/balanceofpayments/bulletins/uktrade/'' when ''labour'' then ''employmentandlabourmarket/peopleinwork/employmentandemployeetypes/bulletins/uklabourmarket/'' end');
 marker:='lead:=split_part(split_part(clean,''1. Main points'',2),''Back to table of contents'',1);';
 if strpos(s,marker)=0 then raise exception 'ONS main points checkpoint changed';end if;
 s:=replace(s,marker,$m$
 if p_kind='labour' then
  if strpos(clean,'Labour market overview, UK: '||period)=0 then return null;end if;
  lead:=split_part(split_part(clean,'4. Main points',2),'5. Data on labour market',1);
  if length(lead) not between 100 and 24000 then return null;end if;
  -- Reference period is distinct from the bulletin's issue month.
  cmp:=to_char(to_date('01 '||period,'DD Month YYYY')-interval '4 months','FMMonth')||' to '||to_char(to_date('01 '||period,'DD Month YYYY')-interval '2 months','FMMonth YYYY');
  select count(*) into n from regexp_matches(lead,'The UK unemployment rate for people aged 16 years and over was estimated at ([0-9]+[.][0-9]+)% in '||cmp,'gi');
  if n<>1 then return null;end if;
  m:=regexp_match(lead,'The UK unemployment rate for people aged 16 years and over was estimated at ([0-9]+[.][0-9]+)% in '||cmp,'i');
  select count(*) into n from regexp_matches(lead,'The UK employment rate [(]based on the LFS[)] for people aged 16 to 64 years, including both employees and self-employed, was estimated at ([0-9]+[.][0-9]+)% for '||cmp,'gi');
  if n<>1 then return null;end if;
  t:=regexp_match(lead,'The UK employment rate [(]based on the LFS[)] for people aged 16 to 64 years, including both employees and self-employed, was estimated at ([0-9]+[.][0-9]+)% for '||cmp,'i');
  if m[1]::numeric not between 0 and 30 or t[1]::numeric not between 30 and 95 then return null;end if;
  return jsonb_build_object('unemployment_percent',m[1]::numeric,'employment_percent',t[1]::numeric,'reference_period',cmp,'issue_period',period);
 end if;
 lead:=split_part(split_part(clean,'1. Main points',2),'Back to table of contents',1);$m$);
 execute s;
 s:=pg_get_functiondef('public.news_ons_document_claim(uuid,uuid)'::regprocedure);
 if strpos(s,'gdpmonthlyestimateuk|indexofproductionuk|uktrade')=0 or strpos(s,'when ''uk trade'' then ''trade'' end')=0 then raise exception 'ONS claim checkpoint changed';end if;
 s:=replace(s,'gdpmonthlyestimateuk|indexofproductionuk|uktrade','gdpmonthlyestimateuk|indexofproductionuk|uktrade|uklabourmarket');
 s:=replace(s,'GDP monthly estimate, UK|Index of Production, UK|UK Trade','GDP monthly estimate, UK|Index of Production, UK|UK Trade|UK Labour Market');
 s:=replace(s,'when ''uk trade'' then ''trade'' end','when ''uk trade'' then ''trade'' when ''uk labour market'' then ''labour'' end');
 s:=replace(s,'else ''uktrade'' end','when ''labour'' then ''uklabourmarket'' else ''uktrade'' end');
 s:=replace(s,'else ''economy/nationalaccounts/balanceofpayments/bulletins/uktrade/'' end','when ''labour'' then ''employmentandlabourmarket/peopleinwork/employmentandemployeetypes/bulletins/uklabourmarket/'' else ''economy/nationalaccounts/balanceofpayments/bulletins/uktrade/'' end');
 s:=replace(s,'order by a0.original_published_at desc,a0.id','order by case when a0.original_url=''https://www.ons.gov.uk/releases/uklabourmarketdecember2026'' then 0 else 1 end,a0.original_published_at desc,a0.id');
 execute s;
 s:=pg_get_functiondef('public.news_ons_document_finish(uuid,uuid,uuid,text,text,text)'::regprocedure);
 marker:='if j.kind=''trade'' then';
 if strpos(s,marker)=0 then raise exception 'ONS finish checkpoint changed';end if;
 s:=replace(s,marker,$m$if j.kind='labour' then
  if a.original_url='https://www.ons.gov.uk/releases/uklabourmarketdecember2026' and now()<'2026-12-15 07:00:00+00' then raise exception 'Release embargo';end if;
  ttl:='UK unemployment rate at '||(facts->>'unemployment_percent')||'% in '||(facts->>'reference_period');
  summ:='The ONS estimated UK unemployment at '||(facts->>'unemployment_percent')||'% and employment at '||(facts->>'employment_percent')||'% for '||(facts->>'reference_period')||'.';
  body:=summ||' The unemployment rate refers to economically active people aged 16 and above, while the employment rate refers to people aged 16 to 64. These Labour Force Survey estimates refer to a three-month period, not a single month.';
 elsif j.kind='trade' then$m$);
 execute s;
end $patch$;
commit;