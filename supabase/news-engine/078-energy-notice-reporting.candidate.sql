begin;
-- Narrow official energy-infrastructure procedural reporting; no price/impact forecasts.
create or replace function fx_news_evidence.stage_energy_notice_reports(p_limit integer default 2)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare item record; robots record; doc record; ids text[]; parts text[]; d date; u text; clean text; normalized text; why text; stage text; report_title text; report_summary text; report_body text; checked integer:=0; approved integer:=0; held integer:=0; remaining integer;
begin
 if not exists(select 1 from fx_news_evidence.controls where singleton and publishing_enabled) or not pg_try_advisory_xact_lock(788640239) then return '{"status":"paused_or_busy"}';end if;
 -- Share the existing trade-reporting daily GovInfo quota; never exceed 30 combined document checks.
 select greatest(0,30-count(*)) into remaining from fx_news_evidence.auto_reporting_attempts where checked_at>=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC' and (reason like 'fr_trade_%' or reason like 'fr_energy_%');
 remaining:=least(remaining,greatest(0,least(2,coalesce(p_limit,2))));
 if remaining=0 then return '{"status":"quota"}';end if;
 if not exists(select 1 from public.news_articles a join fx_news_evidence.source_reviews r using(source_id) where a.status='pending_review' and not a.is_sample and r.organization='Federal Energy Regulatory Commission' and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.federalregister.gov/reader-aids/policy/legal-status' and a.original_published_at between now()-interval '14 days' and now() and a.title~* '^[^;]{3,120}; Notice of (Availability of the Environmental Assessment for|Schedule for the Preparation of an Environmental Assessment for) (the )?(Proposed )?[^;]{3,170}$' and not exists(select 1 from fx_news_evidence.auto_reporting_attempts t where t.article_id=a.id) and not exists(select 1 from fx_news_evidence.approved_reporting x where x.article_id=a.id)) then return '{"status":"not_due"}';end if;
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_TIMEOUT_MS','5000');
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS','3000');
 perform fx_calendar_transport.http_set_curlopt('CURLOPT_USERAGENT','FXBrokerUpdatesBot/1.0 (+https://www.forexbrokerupdates.com/about/)');
 select * into robots from fx_calendar_transport.http_get('https://www.govinfo.gov/robots.txt');
 if robots.status<>200 or encode(sha256(convert_to(robots.content,'UTF8')),'hex')<>'44c5698f1245cef059b8722b6108a87a128c61dbf4c25fbe11402952b805309c' then
 perform fx_calendar_transport.http_reset_curlopt();return '{"status":"robots_review_required"}';end if;
 for item in select a.id,a.title,a.original_url,a.original_published_at,r.rights_url from public.news_articles a join fx_news_evidence.source_reviews r using(source_id)
 where a.status='pending_review' and not a.is_sample and r.organization='Federal Energy Regulatory Commission' and r.commercial_use_approved and r.verification_status='verified' and r.rights_url='https://www.federalregister.gov/reader-aids/policy/legal-status' and a.original_published_at between now()-interval '14 days' and now()
 and a.title~* '^[^;]{3,120}; Notice of (Availability of the Environmental Assessment for|Schedule for the Preparation of an Environmental Assessment for) (the )?(Proposed )?[^;]{3,170}$'
 and coalesce(a.needs_review_reason,'') not like 'Potential duplicate event:%' and not exists(select 1 from fx_news_evidence.auto_reporting_attempts t where t.article_id=a.id) and not exists(select 1 from fx_news_evidence.approved_reporting x where x.article_id=a.id)
 order by a.original_published_at desc,a.id limit remaining for update of a skip locked
 loop
 checked:=checked+1;why:=null;
 begin
 ids:=regexp_match(item.original_url,'^https://www[.]federalregister[.]gov/documents/([0-9]{4})/([0-9]{2})/([0-9]{2})/([0-9]{4}-[0-9]{5})/[a-z0-9-]+$');
 parts:=regexp_match(item.title,'^([^;]{3,120}); Notice of (Availability of the Environmental Assessment for|Schedule for the Preparation of an Environmental Assessment for) (?:the )?(?:Proposed )?([^;]{3,170})$','i');
 d:=(item.original_published_at at time zone 'America/New_York')::date;
 if ids is null or parts is null or to_char(d,'YYYY/MM/DD')<>ids[1]||'/'||ids[2]||'/'||ids[3] or left(ids[4],4)<>ids[1] or (parts[1]||' '||parts[3]) !~* 'gas|pipeline|energy|compressor' then why:='fr_energy_identity';
 else
 u:='https://www.govinfo.gov/content/pkg/FR-'||to_char(d,'YYYY-MM-DD')||'/html/'||ids[4]||'.htm';
 select * into doc from fx_calendar_transport.http_get(u);
 if doc.status<>200 or doc.content_type not ilike '%text/html%' or octet_length(doc.content)>524288 then why:='fr_energy_source_unavailable';
 else
 clean:=regexp_replace(regexp_replace(doc.content,'<[^>]+>',' ','g'),'[[:space:]]+',' ','g');
 normalized:=regexp_replace(lower(left(clean,12000)),'[^a-z0-9]+',' ','g');
 if strpos(clean,'[FR Doc No: '||ids[4]||']')=0 or strpos(normalized,'department of energy federal energy regulatory commission')=0
 or strpos(normalized,regexp_replace(lower(item.title),'[^a-z0-9]+',' ','g'))=0 then why:='fr_energy_document_mismatch';
 else
 stage:=case when parts[2] ilike 'Availability%' then 'assessment available' else 'assessment schedule' end;
 report_title:='US energy regulator issues '||stage||' notice: '||parts[3];
 report_summary:='FERC published a procedural environmental-review notice concerning '||parts[3]||' on '||to_char(d,'FMMonth FMDD, YYYY')||'.';
 report_body:='On '||to_char(d,'FMMonth FMDD, YYYY')||', the US Federal Energy Regulatory Commission published a notice concerning '||parts[3]||', naming '||parts[1]||'. '||case when stage='assessment available' then 'The notice concerns availability of an environmental assessment.' else 'The notice concerns scheduling preparation of an environmental assessment.' end||' This is an administrative environmental-review milestone, not confirmation of project approval, construction, commercial operation or any change in energy prices. Readers can consult the official document for its precise scope, timetable and procedural requirements. Source: Federal Energy Regulatory Commission, Federal Register document '||ids[4]||'; official Government Publishing Office text: '||u||'.';
 insert into fx_news_evidence.approved_reporting(article_id,title,summary,body,evidence_url,rights_url,approval_policy,evidence_hash,evidence_checked_at) values(item.id,report_title,report_summary,report_body,item.original_url,item.rights_url,'fr_energy_notice_v1',encode(sha256(convert_to(doc.content,'UTF8')),'hex'),now()) on conflict(article_id) do nothing;
 if found then approved:=approved+1;else why:='fr_energy_already_approved';end if;
 end if;
 end if;
 end if;
 exception when others then why:='fr_energy_verification_error';end;
 insert into fx_news_evidence.auto_reporting_attempts(article_id,state,reason) values(item.id,case when why is null then 'approved' else 'review' end,coalesce(why,'fr_energy_notice_v1')) on conflict(article_id) do nothing;
 if why is not null then held:=held+1;end if;
 end loop;
 perform fx_calendar_transport.http_reset_curlopt();
 return jsonb_build_object('checked',checked,'approved',approved,'held',held);
exception when others then
 perform fx_calendar_transport.http_reset_curlopt();return jsonb_build_object('status','verification_failed','sqlstate',SQLSTATE);
end $fn$;
revoke all on function fx_news_evidence.stage_energy_notice_reports(integer) from public,anon,authenticated,service_role;
commit;
