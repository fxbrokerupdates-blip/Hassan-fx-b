begin;
-- ONS document jobs piggyback on the existing authenticated collector host lease.
create table fx_news_evidence.ons_document_jobs(
 article_id uuid primary key references public.news_articles(id) on delete cascade,
 source_id uuid not null references public.news_sources(id),
 bulletin_url text not null check(bulletin_url ~ '^https://www[.]ons[.]gov[.]uk/(economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk|economy/economicoutputandproductivity/output/bulletins/indexofproduction|economy/nationalaccounts/balanceofpayments/bulletins/uktrade)/[a-z]+[0-9]{4}$'),
 kind text not null check(kind in ('gdp','production','trade')),
 period text not null, release_date date not null,
 attempts integer not null check(attempts between 1 and 3),
 collector_lease uuid not null, claimed_at timestamptz not null default now(),
 state text not null check(state in ('claimed','retry','review','approved')),
 evidence_hash text check(evidence_hash ~ '^[a-f0-9]{64}$'),
 evidence_checked_at timestamptz, facts jsonb, reason text
);
alter table fx_news_evidence.ons_document_jobs enable row level security;
revoke all on fx_news_evidence.ons_document_jobs from public,anon,authenticated,service_role;
grant select,insert,update on fx_news_evidence.ons_document_jobs to service_role;
create or replace function fx_news_evidence.parse_ons_monthly_gdp(p_html text,p_month text,p_year integer,p_release_date date)
returns jsonb language plpgsql immutable security invoker set search_path=pg_catalog as $fn$
declare clean text; lead text; monthly numeric; quarterly numeric; period text; slug text; n int; distinct_n int; cmp text;
begin
 if p_html is null or octet_length(p_html)>2000000 or p_month is null or p_year is null or p_release_date is null or p_month not in ('January','February','March','April','May','June','July','August','September','October','November','December') or p_year not between 2000 and 2100 then return null; end if;
 period:=p_month||' '||p_year::text;slug:=lower(p_month)||p_year::text;
 cmp:=to_char(to_date('01 '||period,'DD Month YYYY')-interval '3 months','FMMonth YYYY');
 if strpos(p_html,'https://www.ons.gov.uk/economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/'||slug)=0 or p_html !~ '"license"[[:space:]]*:[[:space:]]*"https?://www[.]nationalarchives[.]gov[.]uk/doc/open-government-licence/version/3/"' or p_html !~ '"publisher"[[:space:]]*:[[:space:]]*[{][^}]*"name"[[:space:]]*:[[:space:]]*"Office for National Statistics"' then return null;end if;
 clean:=regexp_replace(regexp_replace(regexp_replace(p_html,'<(script|style)([[:space:]][^>]*)?>.*?</\1>',' ','gis'),'<[^>]+>',' ','g'),'[[:space:]]+',' ','g');
 if strpos(clean,'GDP monthly estimate, UK: '||period)=0 or strpos(clean,'Release date: '||to_char(p_release_date,'FMDD FMMonth YYYY'))=0 then return null; end if;
 lead:=split_part(split_part(clean,'1. Main points',2),'Back to table of contents',1);
 if length(lead) not between 80 and 12000 or strpos(lead,'three months to '||period||', compared with the three months to '||cmp)=0 then return null;end if;
 select count(*),count(distinct v),min(v) into n,distinct_n,quarterly from (select case when lower(m[1]) in ('saw no growth','was unchanged') then 0 else substring(m[1] from '[0-9]+[.][0-9]+')::numeric*case when m[1] ilike 'fell%' then -1 else 1 end end v from regexp_matches(split_part(lead,'In the month to',1),'Real gross domestic product [(]GDP[)] (saw no growth|was unchanged|grew by [0-9]+[.][0-9]+%|fell by [0-9]+[.][0-9]+%)[;,.]','gi') m) z;
 if n<>1 or distinct_n<>1 then return null;end if;
 select count(*),count(distinct v),min(v) into n,distinct_n,monthly from (select case when lower(m[1]) in ('saw no growth','was unchanged') then 0 else substring(m[1] from '[0-9]+[.][0-9]+')::numeric*case when m[1] ilike 'fell%' then -1 else 1 end end v from regexp_matches(lead,'Monthly GDP (saw no growth|was unchanged|grew by [0-9]+[.][0-9]+%|fell by [0-9]+[.][0-9]+%) in '||period||'[;,.]','gi') m) z;
 if n<>1 or distinct_n<>1 or abs(monthly)>20 or abs(quarterly)>30 then return null;end if;
 return jsonb_build_object('reference_period',period,'monthly_percent',monthly,'three_month_percent',quarterly,'release_date',p_release_date,'bulletin_url','https://www.ons.gov.uk/economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/'||slug);
end $fn$;
create function fx_news_evidence.parse_ons_bulletin(p_html text,p_kind text,p_month text,p_year int,p_date date,p_url text)
returns jsonb language plpgsql immutable security invoker set search_path=pg_catalog as $fn$
declare clean text; lead text; period text; m text[]; t text[]; n int; monthly numeric; three_month numeric; cmp text; meta jsonb; meta_text text; expected text;
begin
 if p_html is null or octet_length(p_html)>2000000 or p_month not in ('January','February','March','April','May','June','July','August','September','October','November','December') or p_year not between 2000 and 2100 or p_date is null then return null;end if;
 period:=p_month||' '||p_year;cmp:=to_char(to_date('01 '||period,'DD Month YYYY')-interval '3 months','FMMonth YYYY');
 expected:='https://www.ons.gov.uk/'||case p_kind when 'gdp' then 'economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/' when 'production' then 'economy/economicoutputandproductivity/output/bulletins/indexofproduction/' when 'trade' then 'economy/nationalaccounts/balanceofpayments/bulletins/uktrade/' end||lower(p_month)||p_year;
 if p_url is distinct from expected then return null;end if;
 -- Reject ambiguous or malformed JSON-LD, unreviewed licences and mismatched document identity.
 for meta_text in select x[1] from regexp_matches(p_html,'<script[^>]*type=["'']application/ld[+]json["''][^>]*>(.*?)</script>','gis') x loop
  begin meta:=meta_text::jsonb; exception when others then continue;end;
  if meta->>'url'=p_url and meta#>>'{publisher,name}'='Office for National Statistics' and meta->>'license' in ('http://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/','https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/') and left(meta->>'datePublished',10)=p_date::text then exit;end if;
  meta:=null;
 end loop;
 if meta is null or meta->>'url' is distinct from p_url then return null;end if;
 -- Corrections on a previously published item are not overwritten by this job.
 if p_kind='gdp' then return fx_news_evidence.parse_ons_monthly_gdp(p_html,p_month,p_year,p_date);end if;
 clean:=regexp_replace(regexp_replace(regexp_replace(p_html,'<(script|style)([[:space:]][^>]*)?>.*?</\1>',' ','gis'),'<[^>]+>',' ','g'),'[[:space:]]+',' ','g');
 if strpos(clean,'Release date: '||to_char(p_date,'FMDD FMMonth YYYY'))=0 then return null;end if;
 lead:=split_part(split_part(clean,'1. Main points',2),'Back to table of contents',1);
 if length(lead) not between 80 and 12000 then return null;end if;
 if p_kind='production' then
  if strpos(clean,'Index of Production, UK: '||period)=0 then return null;end if;
  select count(*) into n from regexp_matches(lead,'Monthly production output was estimated to have (increased|decreased) by ([0-9]+[.][0-9]+)% in '||period,'gi');if n<>1 then return null;end if;
  m:=regexp_match(lead,'Monthly production output was estimated to have (increased|decreased) by ([0-9]+[.][0-9]+)% in '||period,'i');
  select count(*) into n from regexp_matches(lead,'Production output was estimated to have (increased|decreased) [(](up|down) by ([0-9]+[.][0-9]+)%[)] in the three months to '||period||', compared with the three months to '||cmp,'gi');if n<>1 then return null;end if;
  t:=regexp_match(lead,'Production output was estimated to have (increased|decreased) [(](up|down) by ([0-9]+[.][0-9]+)%[)] in the three months to '||period||', compared with the three months to '||cmp,'i');
  if (lower(t[1])='increased') is distinct from (lower(t[2])='up') then return null;end if;
  monthly:=m[2]::numeric*case when lower(m[1])='decreased' then -1 else 1 end;
  three_month:=t[3]::numeric*case when lower(t[1])='decreased' then -1 else 1 end;
  if abs(monthly)>30 or abs(three_month)>40 then return null;end if;
  return jsonb_build_object('monthly_percent',monthly,'three_month_percent',three_month,'reference_period',period);
 elsif p_kind='trade' then
  if strpos(lower(clean),lower('UK trade: '||period))=0 then return null;end if;
  select count(*) into n from regexp_matches(lead,'The total goods and services trade deficit (widened|narrowed) by £([0-9]+[.][0-9]+) billion to £([0-9]+[.][0-9]+) billion in the three months to '||period,'gi');if n<>1 then return null;end if;
  m:=regexp_match(lead,'The total goods and services trade deficit (widened|narrowed) by £([0-9]+[.][0-9]+) billion to £([0-9]+[.][0-9]+) billion in the three months to '||period,'i');
  if m[2]::numeric>100 or m[3]::numeric>250 or (lower(m[1])='widened' and m[2]::numeric>m[3]::numeric) then return null;end if;
  return jsonb_build_object('deficit_change',m[2]::numeric*case when lower(m[1])='narrowed' then -1 else 1 end,'deficit_billion',m[3]::numeric,'reference_period',period);
 end if;
 return null;
end $fn$;
revoke all on function fx_news_evidence.parse_ons_bulletin(text,text,text,int,date,text) from public,anon,authenticated,service_role;
grant execute on function fx_news_evidence.parse_ons_bulletin(text,text,text,int,date,text),fx_news_evidence.parse_ons_monthly_gdp(text,text,integer,date) to service_role;
create function public.news_ons_document_claim(p_source uuid,p_lease uuid)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare a record; m text[]; k text; u text; j fx_news_evidence.ons_document_jobs%rowtype;
begin
 if not exists(select 1 from fx_news_evidence.edge_config where singleton and enabled) then return null;end if;
 if not exists(select 1 from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id) join fx_news_evidence.feed_policies f using(endpoint)
 where e.source_id=p_source and e.lease=p_lease and e.lease_until>now() and e.approved and e.host='www.ons.gov.uk' and f.active and f.organization='Office for National Statistics' and r.organization=f.organization and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.ons.gov.uk/help/terms-conditions' and f.rights_url=r.rights_url) then return null;end if;
 if not pg_try_advisory_xact_lock(820005091) then return null;end if;
 if exists(select 1 from fx_news_evidence.ons_document_jobs where claimed_at>now()-interval '55 minutes') then return null;end if;
 select a0.id,a0.title,a0.original_url,a0.original_published_at into a
 from public.news_articles a0 left join fx_news_evidence.ons_document_jobs q on q.article_id=a0.id
 where a0.source_id=p_source and a0.status='pending_review' and not a0.is_sample and a0.original_published_at between now()-interval '14 days' and now()
 and a0.original_url ~ '^https://www[.]ons[.]gov[.]uk/releases/(gdpmonthlyestimateuk|indexofproductionuk|uktrade)[a-z]+[0-9]{4}(timeseries)?$'
 and a0.title ~* '^(GDP monthly estimate, UK|Index of Production, UK|UK Trade): (January|February|March|April|May|June|July|August|September|October|November|December) [0-9]{4}( time series)?$'
 and coalesce(a0.needs_review_reason,'') not like 'Potential duplicate event:%'
 and (q.article_id is null or (q.state in ('retry','claimed') and q.attempts<3 and q.claimed_at<=now()-interval '55 minutes'))
 and not exists(select 1 from fx_news_evidence.approved_reporting r where r.article_id=a0.id)
 order by a0.original_published_at desc,a0.id limit 1 for update of a0 skip locked;
 if not found then return null;end if;
 m:=regexp_match(a.title,'^(GDP monthly estimate, UK|Index of Production, UK|UK Trade): ([A-Za-z]+) ([0-9]{4})( time series)?$','i');
 k:=case lower(m[1]) when 'gdp monthly estimate, uk' then 'gdp' when 'index of production, uk' then 'production' when 'uk trade' then 'trade' end;
 if a.original_url !~ ('^https://www[.]ons[.]gov[.]uk/releases/'||case k when 'gdp' then 'gdpmonthlyestimateuk' when 'production' then 'indexofproductionuk' else 'uktrade' end||lower(m[2])||m[3]||'(timeseries)?$') then return null;end if;
 u:='https://www.ons.gov.uk/'||case k when 'gdp' then 'economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/' when 'production' then 'economy/economicoutputandproductivity/output/bulletins/indexofproduction/' else 'economy/nationalaccounts/balanceofpayments/bulletins/uktrade/' end||lower(m[2])||m[3];
 -- No duplicate publication of the bulletin under its alternate calendar/dataset URL.
 if exists(select 1 from public.news_articles b join fx_news_evidence.approved_reporting ar on ar.article_id=b.id where b.id<>a.id and (b.original_url=u or strpos(ar.body,u)>0)) then return null;end if;
 insert into fx_news_evidence.ons_document_jobs(article_id,source_id,bulletin_url,kind,period,release_date,attempts,collector_lease,state)
 values(a.id,p_source,u,k,initcap(m[2])||' '||m[3],(a.original_published_at at time zone 'Europe/London')::date,1,p_lease,'claimed')
 on conflict(article_id) do update set attempts=ons_document_jobs.attempts+1,collector_lease=excluded.collector_lease,claimed_at=now(),state='claimed' where ons_document_jobs.attempts<3 and ons_document_jobs.state in ('retry','claimed')
 returning * into j;
 if not found then return null;end if;
 return jsonb_build_object('id',j.article_id,'url',j.bulletin_url,'kind',j.kind);
end $fn$;
create function public.news_ons_document_finish(p_source uuid,p_lease uuid,p_id uuid,p_status text,p_html text,p_hash text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare j fx_news_evidence.ons_document_jobs%rowtype; a public.news_articles%rowtype; facts jsonb; h text; ttl text; summ text; body text; label text; outcome text;
begin
 select * into j from fx_news_evidence.ons_document_jobs where article_id=p_id and source_id=p_source and collector_lease=p_lease and state='claimed' for update;
 if not found or not exists(select 1 from fx_news_evidence.edge_sources e join fx_news_evidence.source_reviews r using(source_id) join fx_news_evidence.feed_policies f using(endpoint) where e.source_id=p_source and e.lease=p_lease and e.lease_until>now() and e.approved and e.host='www.ons.gov.uk' and f.active and r.organization='Office for National Statistics' and f.organization=r.organization and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.ons.gov.uk/help/terms-conditions' and f.rights_url=r.rights_url) then raise exception 'Invalid ONS lease or rights';end if;
 if p_status is distinct from 'ok' then
  outcome:=case when p_status in ('timeout','temporary_http') and j.attempts<3 then 'retry' else 'review' end;
  update fx_news_evidence.ons_document_jobs set state=outcome,reason=left(coalesce(p_status,'unknown'),80) where article_id=p_id;return jsonb_build_object('status',outcome);
 end if;
 select * into a from public.news_articles where id=p_id and source_id=p_source and status='pending_review' and not is_sample and original_published_at<=now() for update;
 if not found or (a.original_published_at at time zone 'Europe/London')::date<>j.release_date or coalesce(a.needs_review_reason,'') like 'Potential duplicate event:%' then raise exception 'Article changed';end if;
 if p_html is null or octet_length(p_html)>2000000 then raise exception 'Invalid document';end if;
 h:=encode(sha256(convert_to(p_html,'UTF8')),'hex');
 if h is distinct from p_hash then raise exception 'Evidence hash mismatch';end if;
 facts:=fx_news_evidence.parse_ons_bulletin(p_html,j.kind,split_part(j.period,' ',1),split_part(j.period,' ',2)::int,j.release_date,j.bulletin_url);
 if facts is null then update fx_news_evidence.ons_document_jobs set state='review',reason='ambiguous_document',evidence_hash=h,evidence_checked_at=now() where article_id=p_id;return '{"status":"review"}';end if;
 if exists(select 1 from public.news_articles b join fx_news_evidence.approved_reporting ar on ar.article_id=b.id where b.id<>a.id and (b.original_url=j.bulletin_url or strpos(ar.body,j.bulletin_url)>0)) then update fx_news_evidence.ons_document_jobs set state='review',reason='duplicate_or_revision',evidence_hash=h,evidence_checked_at=now(),facts= news_ons_document_finish.facts where article_id=p_id;return '{"status":"review"}';end if;
 if j.kind='trade' then
  ttl:='UK trade deficit reaches £'||(facts->>'deficit_billion')||' billion in three months to '||j.period;
  summ:='The ONS reported a goods and services trade deficit of £'||(facts->>'deficit_billion')||' billion over the three months to '||j.period||', a change of £'||(facts->>'deficit_change')||' billion in the deficit.';
  body:='The official UK trade bulletin reports the balance of exports and imports of goods and services. The three-month deficit was £'||(facts->>'deficit_billion')||' billion. The change in the size of the deficit was £'||(facts->>'deficit_change')||' billion. This is a three-month value, not a monthly percentage change.';
 else
  label:=case j.kind when 'gdp' then 'UK real GDP' else 'UK production output' end;
  ttl:=label||': '||(facts->>'monthly_percent')||'% monthly change in '||j.period;
  summ:=label||' changed '||(facts->>'monthly_percent')||'% on the month and '||(facts->>'three_month_percent')||'% over the three months to '||j.period||' compared with the previous three months.';
  body:=summ||' The monthly and rolling three-month estimates measure distinct comparison periods.';
 end if;
 body:=body||' Released by the Office for National Statistics on '||to_char(j.release_date,'FMDD FMMonth YYYY')||'. Estimates may be revised; consult the original statistical bulletin and its revision notices. No immediate currency, commodity or monetary policy reaction is inferred. Crown copyright, Open Government Licence v3.0: https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/. Source: '||j.bulletin_url||'.';
 insert into fx_news_evidence.approved_reporting(article_id,title,summary,body,evidence_url,rights_url,approval_policy,evidence_hash,evidence_checked_at)
 values(p_id,ttl,summ,body,a.original_url,'https://www.ons.gov.uk/help/terms-conditions','ons_'||j.kind||'_v1',h,now()) on conflict(article_id) do nothing;
 if not found then update fx_news_evidence.ons_document_jobs set state='review',reason='already_approved' where article_id=p_id;return '{"status":"review"}';end if;
 update fx_news_evidence.ons_document_jobs q set state='approved',reason='verified',evidence_hash=h,evidence_checked_at=now(),facts=news_ons_document_finish.facts where q.article_id=p_id;
 return '{"status":"approved"}';
end $fn$;
revoke all on function public.news_ons_document_claim(uuid,uuid),public.news_ons_document_finish(uuid,uuid,uuid,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.news_ons_document_claim(uuid,uuid),public.news_ons_document_finish(uuid,uuid,uuid,text,text,text) to service_role;
commit;