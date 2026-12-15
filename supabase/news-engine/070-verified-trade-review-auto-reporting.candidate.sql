begin;

CREATE OR REPLACE FUNCTION fx_news_evidence.stage_trade_review_reports(p_limit integer DEFAULT 3)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO 'pg_catalog'
AS $fn$
declare item record; robots record; doc record; d date; day_label text; id_match text[]; title_match text[]; u text; clean text; head text; facts text; outcome text; report_title text; report_summary text; report_body text; why text; checked integer:=0; approved integer:=0; held integer:=0; remaining integer;
begin
 if not exists(select 1 from fx_news_evidence.controls where singleton and publishing_enabled) or not pg_try_advisory_xact_lock(788640239) then return '{"status":"paused_or_busy"}';end if;
 select greatest(0,30-count(*)) into remaining from fx_news_evidence.auto_reporting_attempts where checked_at>=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC' and reason like 'fr_trade_%';
 remaining:=least(remaining,greatest(0,least(3,p_limit)));
 if remaining=0 or not exists(select 1 from public.news_articles a join fx_news_evidence.source_reviews r using(source_id) where a.status='pending_review' and not a.is_sample and r.organization='International Trade Administration' and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.federalregister.gov/reader-aids/policy/legal-status' and a.original_published_at between now()-interval '14 days' and now() and a.title~* '^[^:]{3,170}: Final Results of (Antidumping|Countervailing) Duty Administrative Review[;,] [0-9]{4}(-[0-9]{4})?$' and not exists(select 1 from fx_news_evidence.auto_reporting_attempts t where t.article_id=a.id) and not exists(select 1 from fx_news_evidence.approved_reporting x where x.article_id=a.id)) then return '{"status":"not_due"}';end if;
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','5000');
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','3000');
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_USERAGENT','FXBrokerUpdatesBot/1.0 (+https://www.forexbrokerupdates.com/about/)');
 -- Fail closed if the independently reviewed GovInfo robots policy changes.
 select * into robots from fx_calendar_transport.http_get('https://www.govinfo.gov/robots.txt');
 if robots.status<>200 or encode(sha256(convert_to(robots.content,'UTF8')),'hex')<>'44c5698f1245cef059b8722b6108a87a128c61dbf4c25fbe11402952b805309c' then
 perform fx_calendar_transport.http_reset_curlopt();return '{"status":"robots_review_required"}';end if;
 for item in
 select a.id,a.title,a.original_url,a.original_published_at,r.rights_url from public.news_articles a join fx_news_evidence.source_reviews r using(source_id)
 where a.status='pending_review' and not a.is_sample and r.organization='International Trade Administration' and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.federalregister.gov/reader-aids/policy/legal-status'
 and a.original_published_at between now()-interval '14 days' and now() and a.title~* '^[^:]{3,170}: Final Results of (Antidumping|Countervailing) Duty Administrative Review[;,] [0-9]{4}(-[0-9]{4})?$'
 and coalesce(a.needs_review_reason,'') not like 'Potential duplicate event:%' and not exists(select 1 from fx_news_evidence.auto_reporting_attempts t where t.article_id=a.id) and not exists(select 1 from fx_news_evidence.approved_reporting x where x.article_id=a.id)
 order by a.original_published_at desc,a.id limit remaining for update of a skip locked
 loop
 checked:=checked+1;why:=null;outcome:=null;
 begin
 id_match:=regexp_match(item.original_url,'^https://www[.]federalregister[.]gov/documents/([0-9]{4})/([0-9]{2})/([0-9]{2})/([0-9]{4}-[0-9]{5})/[a-z0-9-]+$');
 title_match:=regexp_match(item.title,'^([^:]{3,170}): Final Results of (Antidumping|Countervailing) Duty Administrative Review[;,] ([0-9]{4}(?:-[0-9]{4})?)$','i');
 if id_match is null or title_match is null then why:='fr_trade_url_or_title';
 else
 d:=(item.original_published_at at time zone 'America/New_York')::date;
 if to_char(d,'YYYY/MM/DD')<>id_match[1]||'/'||id_match[2]||'/'||id_match[3] or left(id_match[4],4)<>id_match[1] then why:='fr_trade_date';
 else
 u:='https://www.govinfo.gov/content/pkg/FR-'||to_char(d,'YYYY-MM-DD')||'/html/'||id_match[4]||'.htm';
 select * into doc from fx_calendar_transport.http_get(u);
 if doc.status<>200 or doc.content_type not ilike '%text/html%' or octet_length(doc.content)>524288 then why:='fr_trade_source_unavailable';
 else
 clean:=regexp_replace(regexp_replace(doc.content,'<[^>]+>',' ','g'),'[[:space:]]+',' ','g');
 clean:=regexp_replace(clean,'-[[:space:]]+([0-9]{4})','-\1','g');
 head:=split_part(clean,'AGENCY:',1);
 facts:=trim(split_part(split_part(clean,'SUMMARY:',2),'DATES:',1));
 day_label:=to_char(d,'FMMonth FMDD, YYYY');
 if strpos(head,'[FR Doc No: '||id_match[4]||']')=0 or strpos(head,'DEPARTMENT OF COMMERCE International Trade Administration')=0 or strpos(lower(head),lower(item.title))=0 or strpos(clean,'DATES: Applicable '||day_label||'.')=0 or length(facts) not between 60 and 1800 or facts !~* '^The U[.]S[.] Department of Commerce' or facts !~* 'period of review' then why:='fr_trade_identity_or_summary';
 elsif title_match[2] ilike 'Antidumping' then
 if facts~* '(was|were) not sold[^.]{0,220}at less than normal value' and facts !~* 'made sales[^.]{0,220}at less than normal value' then outcome:='Commerce determined that the reviewed sales were not below normal value during the specified review period.';
 elsif facts~* 'made sales[^.]{0,220}at less than normal value' and facts !~* '\m(not|no|except|some|preliminary)\M' then outcome:='Commerce determined that sales covered by the review were below normal value during the specified review period.';
 else why:='fr_trade_ambiguous_antidumping';end if;
 else
 if facts~* 'did not receive countervailable subsidies' and facts !~* 'received countervailable subsidies' then outcome:='Commerce determined that the reviewed producer or exporter did not receive countervailable subsidies during the specified review period.';
 elsif facts~* 'received countervailable subsidies' and facts !~* '\m(not|no|except|some|preliminary|de minimis)\M' then outcome:='Commerce determined that the reviewed producer or exporter received countervailable subsidies during the specified review period.';
 else why:='fr_trade_ambiguous_subsidy';end if;
 end if;
 if why is null and outcome is not null then
 report_title:='US publishes final '||lower(title_match[2])||' review: '||title_match[1]||' ('||title_match[3]||')';
 report_summary:='The Commerce Department published its final administrative review covering '||title_match[1]||' on '||day_label||'. '||outcome;
 report_body:='On '||day_label||', the US Department of Commerce published final results of an existing '||lower(title_match[2])||' duty administrative review covering '||title_match[1]||' for the review period identified as '||title_match[3]||'. '||outcome||' This is a review of the specific covered merchandise and transactions, not a new across-the-board tariff or a claim about all exporters. Consult the official notice for the precise scope, duty rates, assessment instructions and applicable conditions. No current market reaction is inferred.'||E'\n\nSource: International Trade Administration, US Department of Commerce. Federal Register document '||id_match[4]||'. Verified official Government Publishing Office text: '||u;
 insert into fx_news_evidence.approved_reporting(article_id,title,summary,body,evidence_url,rights_url,approval_policy,evidence_hash,evidence_checked_at) values(item.id,report_title,report_summary,report_body,item.original_url,item.rights_url,'fr_trade_final_v1',encode(sha256(convert_to(doc.content,'UTF8')),'hex'),now()) on conflict(article_id) do nothing;
 if found then approved:=approved+1;else why:='fr_trade_already_approved';end if;
 end if;
 end if;
 end if;
 end if;
 exception when others then why:='fr_trade_verification_error';end;
 insert into fx_news_evidence.auto_reporting_attempts(article_id,state,reason) values(item.id,case when why is null and outcome is not null then 'approved' else 'review' end,coalesce(why,'fr_trade_final_v1')) on conflict(article_id) do nothing;
 if why is not null then held:=held+1;end if;
 end loop;
 perform fx_calendar_transport.http_reset_curlopt();
 return jsonb_build_object('checked',checked,'approved',approved,'held',held);
exception when others then
 perform fx_calendar_transport.http_reset_curlopt();
 return jsonb_build_object('status','verification_failed','sqlstate',SQLSTATE);
end $fn$;
REVOKE ALL ON FUNCTION fx_news_evidence.stage_trade_review_reports(integer) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION fx_news_evidence.publish_approved(p_limit integer DEFAULT 10)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare e record;n integer:=0;
begin
if not exists(select 1 from fx_news_evidence.controls where singleton and publishing_enabled) then return 0;end if;
if not pg_try_advisory_xact_lock(788640227) then return 0;end if;
if p_limit>0 then perform fx_news_evidence.stage_trade_review_reports(3);end if;
for e in
select a.id,a.title_fingerprint,a.market,a.original_published_at,r.title,r.summary,r.body
from fx_news_evidence.approved_reporting r join public.news_articles a on a.id=r.article_id join fx_news_evidence.source_reviews s on s.source_id=a.source_id
where r.published_at is null and a.status='pending_review' and not a.is_sample and a.original_url=r.evidence_url and a.original_published_at<=now()
and s.commercial_use_approved and s.verification_status='verified' and s.rights_url=r.rights_url
and coalesce(a.needs_review_reason,'') not like 'Potential duplicate event:%'
order by r.approved_at,a.id limit greatest(0,least(25,p_limit)) for update of a skip locked
loop
 if e.title_fingerprint is not null and length(e.title_fingerprint)>=16 and exists(
 select 1 from public.news_articles a where a.id<>e.id and a.status='published' and not a.is_sample and a.title_fingerprint=e.title_fingerprint and a.market is not distinct from e.market and abs(extract(epoch from (a.original_published_at-e.original_published_at)))<=86400
 ) then
 update public.news_articles set needs_review_reason='Potential duplicate event: matching headline and market within 24 hours; editorial review required' where id=e.id;
 continue;
 end if;
 update public.news_articles set title=e.title,summary=e.summary,content=e.body,content_origin='original',status='published',published_at=now(),noindex=true,show_on_home=true,seo_title=left(e.title,70),seo_description=left(e.summary,160),needs_review_reason=null where id=e.id;
 if found then update fx_news_evidence.approved_reporting set published_at=now() where article_id=e.id;n:=n+1;end if;
end loop;
return n;end $function$
;
commit;