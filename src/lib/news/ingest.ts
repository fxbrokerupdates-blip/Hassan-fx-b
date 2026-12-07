import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { safeFetch, SsrfError } from "@/lib/news/ssrf";
import { fingerprint, normalizeDate, normalizeUrl, parseFeed, similarStory, validArticleUrl, publicationGate, urlHash } from "@/lib/news/parse";
import { classify } from "@/lib/news/classify";
import { sameRegulatorHost,requiresRegulatorReview,isDatedNotice } from "@/lib/news/regulatory-notices";
import { slugify, truncate } from "@/lib/utils";
import {isSecBrokerFeed,parseSecBrokerFilings,secBrokerMapping,secContactUserAgent} from "@/lib/news/sec-filings";

interface Source {
  id: string; name: string; feed_url: string; news_type: "broker" | "trading"; category_id: string | null; broker_id: string | null;
  source_type:string; collection_permitted:boolean;
  country: string | null; refresh_minutes: number; trusted: boolean; auto_publish: boolean; consecutive_failures: number;
  error_count: number; articles_collected: number; etag: string | null; last_modified: string | null;
}
interface PipelineSettings { fetch_timeout_ms: number; max_items_per_source: number; high_risk_keywords: string[]; hot_keywords: string[]; similarity_threshold: number }

export interface RunResult { sourceId: string; status: "success" | "failed" | "skipped"; fetched: number; inserted: number; duplicates: number; review: number; error?: string }

/**
 * Collection → validation → normalization → duplicate detection → classification → (review or publish).
 * Stores only the headline, a short source excerpt (≤300 chars) and the original link — never the full article.
 */
export async function ingestSource(db: SupabaseClient, source: Source, settings: PipelineSettings, trigger: "schedule" | "manual" = "schedule"): Promise<RunResult> {
  const { data: run, error: runError } = await db.from("news_source_runs").insert({ source_id: source.id, trigger }).select("id").single();
  if(runError||!run)throw new Error("Could not start news source run log");
  const result: RunResult = { sourceId: source.id, status: "success", fetched: 0, inserted: 0, duplicates: 0, review: 0 };
  try {
    if(!source.collection_permitted) throw new Error("Source collection permission required");
    const regulator=requiresRegulatorReview(source.source_type);
    const headers: Record<string, string> = {};
    const secFeed=isSecBrokerFeed(source.feed_url);
    if(secFeed){
      const agent=secContactUserAgent(process.env.SEC_EDGAR_CONTACT_EMAIL);
      if(!agent)throw new Error("SEC EDGAR contact email not configured");
      if(source.source_type!=="institution"||source.news_type!=="broker"||!source.broker_id)throw new Error("SEC issuer source configuration invalid");
      const {data:broker,error}=await db.from("brokers").select("slug,name,is_sample,status").eq("id",source.broker_id).maybeSingle();
      if(error||!secBrokerMapping(broker))throw new Error("SEC issuer broker mapping not confirmed");
      headers["User-Agent"]=agent;
    }
    if (source.etag) headers["If-None-Match"] = source.etag;
    if (source.last_modified) headers["If-Modified-Since"] = source.last_modified;
    const res = await safeFetch(source.feed_url, { timeoutMs: settings.fetch_timeout_ms, headers });
    if (res.status === 304) {
      result.status = "skipped";
    } else if (res.status === 429) {
      throw Object.assign(new Error("Rate limited by source (429)"), { http: 429 });
    } else if (res.status >= 400) {
      throw Object.assign(new Error(`HTTP ${res.status}`), { http: res.status });
    } else {
      const items = (secFeed?parseSecBrokerFilings(res.body):parseFeed(res.body)).slice(0, settings.max_items_per_source);
      result.fetched = items.length;
      const [brokerResult, recentResult] = await Promise.all([
        db.from("brokers").select("id,name").eq("status", "active").eq("is_sample",false).limit(2000),
        db.from("news_articles").select("title,title_fingerprint").gte("created_at", new Date(Date.now() - 3 * 86400_000).toISOString()).order("created_at",{ascending:false}).limit(3000),
      ]);
      if(brokerResult.error||recentResult.error)throw new Error("Could not load broker or deduplication records");
      const brokers=brokerResult.data??[];
      const recentTitles=(recentResult.data??[]).map(r=>String(r.title));
      for (const item of items) {
        // validation
        if (!item.title || item.title.length < 8 || !validArticleUrl(item.link)) continue;
        if(regulator&&(!sameRegulatorHost(source.feed_url,item.link)||!isDatedNotice(item.publishedAt))) continue;
        const link = normalizeUrl(item.link);
        const hash = urlHash(link);
        // Similarity alone must not erase changed figures or contradictory headlines.
        if (recentTitles.some(t=>similarStory(t,item.title,settings.similarity_threshold))) { result.duplicates++; continue; }
        const c = classify({ title: item.title, summary: item.summary, trusted: source.trusted, newsType: source.news_type,
          brokers: brokers ?? [], hotKeywords: settings.hot_keywords, riskKeywords: settings.high_risk_keywords });
        const originalDate=normalizeDate(item.publishedAt);
        const gate=publicationGate({regulator,trusted:source.trusted,autoPublish:source.auto_publish,highRisk:c.highRisk,originalDate,link});
        // Collected material always requires individual, version-bound attestation.
        const publish=false;
        const base = slugify(item.title, 120) || "news";
        const row = {
          news_type: source.news_type, slug: `${base}-${hash.slice(0, 6)}`, title: truncate(item.title, 300),
          summary: truncate(item.summary, 300) || null, content: null, content_origin: "source_excerpt",
          category_id: source.category_id, broker_id: regulator?null:(source.broker_id ?? c.brokerId), market: c.market, market_impact:c.marketImpact, country: source.country,
          source_id: source.id, source_name: source.name, original_url: link, original_published_at: originalDate,
          author_name: item.author ? truncate(item.author, 120) : null, priority: c.priority,
          status: publish ? "published" : "pending_review", needs_review_reason: publish?null:[secFeed?"SEC filing metadata: review parent entity and original filing before publication":(gate.reason??"Individual editorial attestation required"),...c.reasons].filter(Boolean).join("; "),
          published_at: publish ? new Date().toISOString() : null, dedupe_hash: hash, title_fingerprint: fingerprint(item.title), show_on_home: true,
        };
        const { error } = await db.from("news_articles").insert(row);
        if (error) { if (error.code === "23505") result.duplicates++; else throw error; continue; }
        recentTitles.push(item.title);
        result.inserted++;
        if (!publish) result.review++;
      }
    }
    const {error: sourceUpdateError}=await db.from("news_sources").update({
      last_fetched_at: new Date().toISOString(), last_error:null,last_success_at: new Date().toISOString(), consecutive_failures: 0, locked_until: null,
      articles_collected: source.articles_collected + result.inserted, etag: res.headers.get("etag") ?? source.etag,
      last_modified: res.headers.get("last-modified") ?? source.last_modified,
      next_run_at: new Date(Date.now() + source.refresh_minutes * 60_000).toISOString(),
    }).eq("id", source.id);
    if(sourceUpdateError)throw new Error("Could not record source success");
  } catch (e) {
    const err = e as Error & { http?: number };
    result.status = "failed";
    result.error = e instanceof SsrfError ? `Blocked: ${err.message}` : err.message?.slice(0, 300) ?? "Unknown error";
    const failures = source.consecutive_failures + 1;
    const backoff = source.refresh_minutes * Math.pow(2, Math.min(failures, 6)); // exponential backoff, capped
    await db.from("news_sources").update({
      last_fetched_at: new Date().toISOString(), last_failure_at: new Date().toISOString(), last_error: result.error,
      error_count: source.error_count + 1, consecutive_failures: failures, locked_until: null,
      next_run_at: new Date(Date.now() + Math.min(backoff, 1440) * 60_000).toISOString(),
    }).eq("id", source.id);
    await db.from("news_source_errors").insert({ source_id: source.id, run_id: run?.id ?? null, message: result.error, http_status: err.http ?? null });
  }
  if (run) {
    const {error:finishError}=await db.from("news_source_runs").update({
      finished_at: new Date().toISOString(), status: result.status === "skipped" ? "skipped" : result.status, fetched: result.fetched,
      inserted: result.inserted, duplicates: result.duplicates, queued_for_review: result.review, error: result.error ?? null,
    }).eq("id", run.id);
    if(finishError)throw new Error("Could not finish news source run log");
  }
  return result;
}

export async function loadPipelineSettings(db: SupabaseClient): Promise<PipelineSettings & { max_sources_per_run: number }> {
  const { data,error } = await db.from("website_settings").select("value").eq("key", "news.pipeline").maybeSingle();
  if(error)throw new Error("Could not load news pipeline settings");
  const v = (data?.value ?? {}) as Partial<PipelineSettings & { max_sources_per_run: number }>;
  const bounded=(value:unknown,fallback:number,min:number,max:number)=>typeof value==="number"&&Number.isFinite(value)?Math.min(max,Math.max(min,value)):fallback;
  const keywords=(value:unknown)=>Array.isArray(value)?value.filter((k):k is string=>typeof k==="string"&&!!k.trim()).slice(0,100):[];
  return {
    fetch_timeout_ms: Math.floor(bounded(v.fetch_timeout_ms,10_000,2000,30_000)),
    max_items_per_source: Math.floor(bounded(v.max_items_per_source,30,1,100)),
    high_risk_keywords:keywords(v.high_risk_keywords),hot_keywords:keywords(v.hot_keywords),
    similarity_threshold:bounded(v.similarity_threshold,0.82,0.75,1),max_sources_per_run:Math.floor(bounded(v.max_sources_per_run,15,1,50)),
  };
}
