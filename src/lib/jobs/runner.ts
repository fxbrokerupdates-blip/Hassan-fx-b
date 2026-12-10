import "server-only";
import { createSupabaseAdmin } from "@/lib/supabase/admin";
import { ingestSource, loadPipelineSettings } from "@/lib/news/ingest";
import { runDailyAutomation } from "@/lib/jobs/automation";
import {sourceBatchLimit} from "@/lib/jobs/budget";
import {dispatchEconomicReminders} from "@/lib/jobs/economic-reminders";
import {dispatchBrokerNewsAlerts} from "@/lib/jobs/broker-news-alerts";
import {dispatchWebPush} from "@/lib/jobs/web-push";
import {dispatchNotificationEmail} from "@/lib/jobs/notification-email";
import {refreshBlsCalendar,refreshOfficialCalendar} from "@/lib/jobs/economic-calendar-refresh";
import {refreshInternationalSeries} from "@/lib/jobs/international-economic-series";
import {refreshEmploymentResults} from "@/lib/jobs/economic-employment-results";
import {refreshBlsSeries} from "@/lib/jobs/bls-public-series";
import {refreshSecondaryCalendar} from "@/lib/jobs/showmytrades-calendar";
import {dispatchIbForward} from "@/lib/jobs/ib-forwarding";

type Handler = (trigger: "schedule" | "manual") => Promise<Record<string, unknown>>;

const handlers: Record<string, Handler> = {
  async economic_employment_release(){const db=createSupabaseAdmin();if(!db)throw Error("Service role not configured");return refreshEmploymentResults(db);},
  async international_series_refresh(){const db=createSupabaseAdmin();if(!db)throw Error("Service role not configured");return refreshInternationalSeries(db);},
  async bls_series_refresh(){const db=createSupabaseAdmin();if(!db)throw Error("Service role not configured");return refreshBlsSeries(db);},
  async economic_secondary_refresh(){const db=createSupabaseAdmin();if(!db)throw Error("Service role not configured");return refreshSecondaryCalendar(db);},
  async economic_calendar_refresh(){return refreshBlsCalendar(createSupabaseAdmin()!);},
  async economic_calendar_bea_refresh(){return refreshOfficialCalendar(createSupabaseAdmin()!,"BEA");},
  async news_refresh(trigger) {
    const db = createSupabaseAdmin()!;
    const settings = await loadPipelineSettings(db);
    const { data: due,error: claimError } = await db.rpc("claim_due_sources", { p_limit: sourceBatchLimit(settings.max_sources_per_run,settings.fetch_timeout_ms), p_lock_seconds: 180 });
    if(claimError)throw new Error("Could not claim permitted news sources");
    const results = [];
    for (const s of (due ?? []) as Parameters<typeof ingestSource>[1][]) results.push(await ingestSource(db, s, settings, trigger));
    const failed=results.filter(r=>r.status==="failed").length;
    if(failed)throw new Error(`News refresh: ${failed} of ${results.length} sources failed; inspect source run logs.`);
    return {sources:results.length,inserted:results.reduce((a,r)=>a+r.inserted,0),failed};
  },
  async publish_scheduled() {
    const { data,error } = await createSupabaseAdmin()!.rpc("publish_due_content");
    if(error)throw new Error("Scheduled publication failed");
    return (data ?? {}) as Record<string, unknown>;
  },
  async presence_prune() {
    const db = createSupabaseAdmin()!;
    const { data: s } = await db.from("website_settings").select("value").eq("key", "analytics.tracking").maybeSingle();
    const { data } = await db.rpc("analytics_prune_presence", { p_offline_seconds: Number((s?.value as { offline_seconds?: number })?.offline_seconds ?? 150) });
    return { removed: data };
  },
  async notifications_dispatch() {
    const db = createSupabaseAdmin()!;
    const reminderStats=await dispatchEconomicReminders(db);
    const {data,error}=await db.from("notifications").select("id").eq("status","scheduled").lte("scheduled_at",new Date().toISOString()).limit(20);
    if(error)throw new Error("Could not load scheduled notifications");
    let delivered=0;
    for(const n of data??[]){const {data:c,error:failure}=await db.rpc("deliver_notification",{p_notification:n.id});if(failure)throw new Error("Scheduled notification delivery failed");delivered+=Number(c??0);}
    const brokerStats=await dispatchBrokerNewsAlerts(db);
    const pushStats=await dispatchWebPush(db);
    const emailStats=await dispatchNotificationEmail(db);
    const ibStats=await dispatchIbForward(db);
    return { notifications: data?.length ?? 0, delivered, ...reminderStats, ...brokerStats,...pushStats,...emailStats,...ibStats };
  },
  async analytics_rollup() {
    const db = createSupabaseAdmin()!;
    const today = new Date().toISOString().slice(0, 10);
    const {data,error}=await db.rpc("analytics_rollup_day",{p_day:today});
    const {data:n,error:scoreError}=await db.rpc("refresh_engagement_scores");
    if(error||scoreError)throw new Error("Analytics rollup failed");
    return { rollup: data, scored: n };
  },
  async analytics_daily() {
    const db = createSupabaseAdmin()!;
    const y = new Date(Date.now() - 86400_000).toISOString().slice(0, 10);
    const results=[await db.rpc("analytics_rollup_day",{p_day:y}),await db.rpc("refresh_engagement_scores"),await db.rpc("compute_retention_cohorts",{p_type:"week",p_count:8}),await db.rpc("compute_retention_cohorts",{p_type:"month",p_count:6})];
    if(results.some(r=>r.error))throw new Error("Daily analytics aggregation failed");
    return { day: y };
  },
  async analytics_purge() {
    const db = createSupabaseAdmin()!;
    const { data: s } = await db.from("website_settings").select("value").eq("key", "analytics.tracking").maybeSingle();
    const days = Number((s?.value as { retention_days?: number })?.retention_days ?? 90);
    const {data,error}=await db.rpc("purge_analytics",{p_event_days:days});
    if(error)throw new Error("Analytics retention cleanup failed");
    const {error:quotaError}=await db.from("ai_attempt_reservations").delete().lt("created_at",new Date(Date.now()-40*86400_000).toISOString());
    if(quotaError)throw new Error("AI attempt retention cleanup failed");
    return {retention_days:days,...(data as object)};
  },
  async daily_content(trigger) {
    return runDailyAutomation(trigger === "manual");
  },
};

export const JOB_KEYS = Object.keys(handlers);

/** Runs a job with a database lock (no overlapping runs across instances) and logs the execution. */
export async function runJob(key: string, trigger: "schedule" | "manual" = "schedule"): Promise<{ ok: boolean; skipped?: boolean; details?: Record<string, unknown>; error?: string }> {
  const db = createSupabaseAdmin();
  if (!db) return { ok: false, error: "Service role not configured" };
  const handler = handlers[key];
  if (!handler) return { ok: false, error: "Unknown job" };
  const { data: locked,error:lockError } = await db.rpc("try_lock_job", { p_key: key, p_seconds: 300, p_force: trigger === "manual" });
  if(lockError)return {ok:false,error:"Could not acquire job lock"};
  if (!locked) return { ok: true, skipped: true };
  const {data:log,error:logError}=await db.from("job_execution_logs").insert({job_key:key,trigger}).select("id").single();
  try {
    if(logError||!log)throw new Error("Could not create job execution log");
    const details = await handler(trigger);
    const {error:finishError}=await db.from("job_execution_logs").update({finished_at:new Date().toISOString(),status:"success",details}).eq("id",log.id).select("id").single();
    if(finishError)throw new Error("Could not finish job execution log");
    const {error:releaseError}=await db.rpc("release_job",{p_key:key,p_status:"success",p_error:null});
    if(releaseError)throw new Error("Could not release job lock");
    return { ok: true, details };
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    await db.from("job_execution_logs").update({ finished_at: new Date().toISOString(), status: "failed", details: { error: msg } }).eq("id", log?.id ?? 0);
    await db.rpc("release_job", { p_key: key, p_status: "failed", p_error: msg });
    await db.from("system_error_logs").insert({ source: `job:${key}`, message: msg.slice(0, 1000) });
    return { ok: false, error: msg };
  }
}

/** Runs every due job (used by the scheduler endpoint). */
export async function runDueJobs(only?: string[]) {
  const db = createSupabaseAdmin();
  if (!db) return [];
  const {data,error}=await db.from("scheduled_jobs").select("key").eq("enabled",true).lte("next_run_at",new Date().toISOString());
  if(error)throw new Error("Could not load due jobs");
  const keys = (data ?? []).map((j) => j.key).filter((k) => !only || only.includes(k));
  const out = [];
  for (const k of keys) out.push({ key: k, ...(await runJob(k, "schedule")) });
  return out;
}
