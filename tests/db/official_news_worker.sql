-- Disposable local stack only. No HTTP request or production connection.
begin;
create schema if not exists fx_news_private;
\ir ../../supabase/official-news-worker.sql
do $$
declare sid uuid; denied uuid; ecb_id uuid; dt text; item text; payload text; stats jsonb; rejected boolean;
begin
 if not fx_news_private.pause_access_denied(403,2,array[403,403]) or not fx_news_private.pause_access_denied(401,5,array[401,401]) then raise exception 'Repeated access denial did not pause source';end if;
 if fx_news_private.pause_access_denied(403,1,array[403,403]) or fx_news_private.pause_access_denied(403,2,array[403,500]) or fx_news_private.pause_access_denied(429,9,array[429,429]) or fx_news_private.pause_access_denied(500,9,array[500,500]) or fx_news_private.pause_access_denied(403,9,array[403]) or fx_news_private.pause_access_denied(null,9,array[403,403]) then raise exception 'Transient or incomplete failure history incorrectly paused source';end if;
 if has_function_privilege('anon','fx_news_private.pause_access_denied(integer,integer,integer[])','EXECUTE') or has_function_privilege('authenticated','fx_news_private.pause_access_denied(integer,integer,integer[])','EXECUTE') then raise exception 'Private access policy execution exposed';end if;
 insert into public.news_sources(name,feed_url,source_type,news_type,enabled,collection_permitted,trusted,auto_publish)
 values('Isolated official RSS fixture','https://www.federalreserve.gov/feeds/press_monetary.xml','central_bank','trading',true,true,true,true) returning id into sid;
 insert into public.news_sources(name,feed_url,source_type,news_type,enabled,collection_permitted)
 values('Isolated forbidden RSS fixture','https://www.federalreserve.gov/feeds/press_monetary.xml','central_bank','trading',true,false) returning id into denied;
 dt:=to_char((now()-interval '1 hour') at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"');
 item:='<item><title>Isolated fixture release rises to 2.1 percent</title><link>https://www.federalreserve.gov/fixture/phase4-1</link><pubDate>'||dt||'</pubDate></item>';
 payload:='<rss><channel>'||item||replace(replace(item,'2.1','21'),'phase4-1','phase4-2')||replace(replace(item,'phase4-1','future'),dt,'2999-01-01T00:00:00Z')||replace(item,'www.federalreserve.gov','www.example.invalid')||'</channel></rss>';
 stats:=fx_news_private.ingest_rss(sid,payload);
 if (stats->>'inserted')::int<>2 then raise exception 'Distinct values must be retained, future and foreign source rejected: %',stats; end if;
 if (select count(*) from public.news_articles where source_id=sid and status='pending_review' and published_at is null)<>2 then raise exception 'Official sources must remain pending editorial review';end if;
 stats:=fx_news_private.ingest_rss(sid,payload);
 if (stats->>'inserted')::int<>0 or (stats->>'duplicates')::int<>2 then raise exception 'Duplicate replay failed: %',stats;end if;
 -- Simulate an already-ingested Node worker row with a differently normalized URL and hash.
 insert into public.news_articles(news_type,slug,title,content_origin,original_url,dedupe_hash,status,is_sample)
 values('trading','cross-worker-existing-fixture','Cross worker existing release','source_excerpt','https://federalreserve.gov/fixture/cross-worker','node-fixture-hash','pending_review',false);
 payload:='<rss><channel><item><title>Cross worker differently titled release</title><link>https://www.federalreserve.gov/fixture/cross-worker/?utm_source=fixture</link><pubDate>'||dt||'</pubDate></item></channel></rss>';
 stats:=fx_news_private.ingest_rss(sid,payload);
 if (stats->>'inserted')::int<>0 or (stats->>'duplicates')::int<>1 then raise exception 'Cross-worker URL dedupe failed: %',stats;end if;
 rejected:=false;
 begin
 insert into public.news_articles(news_type,slug,title,content_origin,original_url,dedupe_hash,status,is_sample)
 values('trading','cross-worker-race-fixture','Distinct hash must not bypass shared URL uniqueness','source_excerpt','https://www.federalreserve.gov/fixture/cross-worker#anchor','different-fixture-hash','pending_review',false);
 exception when unique_violation then rejected:=true;end;
 if not rejected then raise exception 'Database URL dedupe bypass';end if;
 if public.news_source_url_key('https://www.federalreserve.gov/fixture?a=1')=public.news_source_url_key('https://www.federalreserve.gov/fixture?a=2') then raise exception 'Meaningful query parameter incorrectly collapsed';end if;
 stats:=fx_news_private.ingest_rss(sid,'<rss><channel><title>Empty official feed</title></channel></rss>');
 if (stats->>'fetched')::int<>0 then raise exception 'Valid empty RSS should be recognized';end if;
 rejected:=false;
 begin perform fx_news_private.ingest_rss(sid,'<html>not a feed</html>');exception when others then rejected:=true;end;
 if not rejected then raise exception 'Non-RSS document accepted';end if;
 rejected:=false;
 begin perform fx_news_private.ingest_rss(sid,'<!DOCTYPE rss [<!ENTITY x "bad">]><rss><channel/></rss>');exception when others then rejected:=true;end;
 if not rejected then raise exception 'Unsafe XML accepted';end if;
 rejected:=false;
 begin perform fx_news_private.ingest_rss(denied,payload);exception when others then rejected:=true;end;
 if not rejected then raise exception 'Source permission bypass';end if;
 insert into public.news_sources(name,feed_url,source_type,news_type,enabled,collection_permitted)
 values('Isolated ECB RDF fixture','https://www.ecb.europa.eu/rss/statpress.html','institution','trading',true,true) returning id into ecb_id;
 payload:='<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/" xmlns:dc="http://purl.org/dc/elements/1.1/"><channel><title>Isolated ECB RDF</title></channel><item><title>Isolated ECB statistical release</title><link>https://www.ecb.europa.eu/fixture/phase4-rdf</link><dc:date>'||dt||'</dc:date></item></rdf:RDF>';
 stats:=fx_news_private.ingest_rss(ecb_id,payload);
 if (stats->>'inserted')::int<>1 then raise exception 'Existing RDF feed support regressed: %',stats;end if;
 if has_function_privilege('anon','fx_news_private.ingest_rss(uuid,text)','EXECUTE') or has_function_privilege('authenticated','fx_news_private.refresh()','EXECUTE') then raise exception 'Private worker execution exposed';end if;
end $$;
rollback;
\echo PASS: isolated official RSS worker permission, dedupe, date, document and review gates
