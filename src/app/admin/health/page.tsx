import { requirePermission } from "@/lib/auth";
import { createSupabaseServer } from "@/lib/supabase/server";
import { createSupabaseAdmin } from "@/lib/supabase/admin";
import { AdminHeader, Card } from "@/components/admin/ui";
import { isProviderConfigured } from "@/lib/ai/providers";
import { emailConfigured } from "@/lib/email";
import { serverEnv } from "@/lib/server-env";
import { formatDate, timeAgo, cn } from "@/lib/utils";
import {events,ECONOMIC_SCHEDULE_CHECKED,CALENDAR_CURRENCIES} from "@/lib/data/economic-events";
import { newsSourceHealth, newsCollectorHealth, safeSourceError, validHealthDate } from "@/lib/data/news-source-health";

export const metadata = { title: "System Health" };
export const dynamic = "force-dynamic";

type Status = "Connected" | "Not Configured" | "Healthy" | "Degraded" | "Failed";
const TONE: Record<Status, string> = { Connected: "text-emerald-300", Healthy: "text-emerald-300", "Not Configured": "text-white/60", Degraded: "text-amber-300", Failed: "text-red-300" };

export default async function HealthPage() {
  await requirePermission("health.view");
  const supabase = await createSupabaseServer();
  const started = Date.now();
  const ping = await supabase.from("feature_flags").select("key", { head: true, count: "exact" });
  const dbLatency = Date.now() - started;
  const admin = createSupabaseAdmin();
  const [{ data: jobs }, sourceResult, { data: errors }, { data: ai }, storage, pendingNews] = await Promise.all([
    supabase.from("scheduled_jobs").select("key,name,enabled,last_status,last_run_at,next_run_at,interval_minutes"),
    supabase.from("news_sources").select("id,name,enabled,collection_permitted,consecutive_failures,last_success_at,last_fetched_at,next_run_at,refresh_minutes,last_error,articles_collected").order("name"),
    supabase.from("system_error_logs").select("*").order("created_at", { ascending: false }).limit(20),
    supabase.from("ai_usage_logs").select("status,created_at,provider").order("created_at", { ascending: false }).limit(20),
    admin ? admin.storage.listBuckets() : Promise.resolve({ data: null, error: { message: "no service role" } }),
    supabase.from("news_articles").select("id",{head:true,count:"exact"}).eq("status","pending_review").eq("is_sample",false),
  ]);
  const sources=sourceResult.data;
  const settings = await supabase.from("ai_provider_settings").select("active_provider,enabled").eq("id", 1).maybeSingle();
  const lastAi = (ai ?? [])[0];
  const aiStatus: Status = !settings.data?.enabled || !isProviderConfigured(settings.data.active_provider) ? "Not Configured"
    : !lastAi ? "Connected" : lastAi.status === "success" ? "Healthy" : (ai ?? []).slice(0, 5).every((x) => x.status !== "success") ? "Failed" : "Degraded";
  const enabled = (sources ?? []).filter((s) => s.enabled);
  const failing = enabled.filter((s) => s.consecutive_failures > 0).length;
  const collector: Status = newsCollectorHealth(sources??[],!!sourceResult.error);
  const overdue = (jobs ?? []).filter((j) => j.enabled && new Date(j.next_run_at).getTime() < Date.now() - 2 * j.interval_minutes * 60_000);
  const failedJobs = (jobs ?? []).filter((j) => j.last_status === "failed");
  const jobStatus: Status = (jobs ?? []).every((j) => !j.last_run_at) ? "Not Configured" : failedJobs.length ? "Degraded" : overdue.length ? "Degraded" : "Healthy";
  const checks: { name: string; status: Status; detail: string }[] = [
    { name: "Application", status: "Healthy", detail: `Server rendered at ${new Date().toISOString()}` },
    { name: "Database connectivity", status: ping.error ? "Failed" : dbLatency > 1500 ? "Degraded" : "Healthy", detail: ping.error ? "Database query failed" : `Query round-trip ${dbLatency} ms` },
    { name: "Service role (server)", status: admin ? "Connected" : "Not Configured", detail: admin ? "Key present (never exposed to browsers)" : "SUPABASE_SERVICE_ROLE_KEY missing — tracking, jobs and exports disabled" },
    { name: "Storage", status: storage.error ? (admin ? "Failed" : "Not Configured") : "Healthy", detail: storage.error ? "Storage check unavailable" : `${storage.data?.length ?? 0} buckets` },
    { name: "News collector", status: collector, detail: `${enabled.length} enabled sources, ${failing} failing` },
    { name: "Background jobs", status: jobStatus, detail: `${failedJobs.length} failed, ${overdue.length} overdue — scheduler must call /api/cron/run` },
    { name: "Scheduler secret", status: serverEnv.cronSecret.length >= 16 ? "Connected" : "Not Configured", detail: "CRON_SECRET (≥16 chars) required for scheduled jobs" },
    { name: "AI integration", status: aiStatus, detail: lastAi ? `Last request ${timeAgo(lastAi.created_at)}: ${lastAi.status}` : "No requests yet" },
    { name: "Email provider", status: emailConfigured() ? "Connected" : "Not Configured", detail: "Resend (EMAIL_PROVIDER=resend). Not verified until a send succeeds." },
    { name: "Web push (OneSignal)", status: serverEnv.oneSignalKey ? "Connected" : "Not Configured", detail: "Architecture prepared; delivery requires configuration" },
  ];
  // RLS-bound reads only. Count errors are unavailable, never zero or healthy.
  const [brokerTotal,brokerDeposits,brokerLogos,brokerChecks,regTotal,regChecked,regMissing,offers,expiredOffers,fx,cot,bis,ecb,world,macroHealth]=await Promise.all([
    supabase.from("brokers").select("id",{head:true,count:"exact"}).eq("is_sample",false),
    supabase.from("brokers").select("id",{head:true,count:"exact"}).eq("is_sample",false).not("min_deposit","is",null),
    supabase.from("brokers").select("id",{head:true,count:"exact"}).eq("is_sample",false).not("logo_url","is",null),
    supabase.from("brokers").select("id",{head:true,count:"exact"}).eq("is_sample",false).not("last_verified_at","is",null),
    supabase.from("broker_regulations").select("id",{head:true,count:"exact"}),
    supabase.from("broker_regulations").select("id",{head:true,count:"exact"}).eq("status","verified").gte("verified_at",new Date(Date.now()-90*86400000).toISOString()).lte("verified_at",new Date().toISOString()),
    supabase.from("broker_regulations").select("id",{head:true,count:"exact"}).is("license_number",null),
    supabase.from("broker_promotions").select("id",{head:true,count:"exact"}),
    supabase.from("broker_promotions").select("id",{head:true,count:"exact"}).eq("status","active").lt("ends_at",new Date().toISOString()),
    supabase.from("fx_reference_rates").select("period,fetched_at",{count:"exact"}).order("period",{ascending:false}).limit(1),
    supabase.from("cot_currency_positions").select("period,fetched_at",{count:"exact"}).order("period",{ascending:false}).limit(1),
    supabase.from("macro_observations").select("period,fetched_at",{count:"exact"}).eq("provider","BIS").order("period",{ascending:false}).limit(1),
    supabase.from("macro_observations").select("period,fetched_at",{count:"exact"}).eq("provider","ECB").order("period",{ascending:false}).limit(1),
    supabase.from("macro_observations").select("period,fetched_at",{count:"exact"}).eq("provider","World Bank").order("period",{ascending:false}).limit(1),
    supabase.from("macro_source_health").select("provider,last_success,last_attempt,last_error"),
  ]);
  const count=(r:{error:unknown;count:number|null})=>r.error?"Unavailable":r.count??"Unavailable";
  const observationRows=[{name:"ECB exchange reference rates / currency strength",result:fx,days:5},{name:"CFTC currency positioning",result:cot,days:14},{name:"BIS observations",result:bis,days:14},{name:"ECB macro observations",result:ecb,days:45},{name:"World Bank annual indicators",result:world,days:730}];
  const observationStatus=(r:{error:unknown;data:unknown},days:number)=>{
    if(r.error||!Array.isArray(r.data)||!r.data.length)return "Unavailable";
    const age=Date.now()-Date.parse(String(r.data[0]?.period??""));
    if(!Number.isFinite(age)||age<0)return "Under review";
    return age>days*86400000?"Latest observation old":"Recent observation";
  };
  return (
    <div className="space-y-6">
      <AdminHeader title="System" gold="Health" description="Statuses are derived from real checks and recent results. “Connected” means credentials exist but no successful call has proven it yet." />
      <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
        {checks.map((c) => (
          <div key={c.name} data-health-check={c.name} className="card-plain p-4">
            <div className="flex items-center justify-between"><p className="font-semibold">{c.name}</p><span className={cn("text-sm font-bold", TONE[c.status])}>{c.status}</span></div>
            <p className="mt-1 text-xs text-muted">{c.detail}</p>
          </div>
        ))}
      </div>
      <Card title="Financial news sources">
        <p className="mb-3 text-xs text-muted">Pending editorial review: {pendingNews.error ? "Unavailable" : pendingNews.count ?? "Unavailable"}. Collection status does not certify publication or provider access.</p>
        {sourceResult.error ? <p role="alert" className="text-sm text-red-300">Source health unavailable. Check database permissions or connectivity.</p> :
        <div className="overflow-x-auto"><table className="table-clean"><thead><tr><th>Source</th><th>Status</th><th>Last success (UTC)</th><th>Last attempt (UTC)</th><th>Next scheduled (UTC)</th><th>Collected</th><th>Failures</th><th>Latest error</th></tr></thead><tbody>
        {(sources??[]).map(s=>{const state=newsSourceHealth(s);return <tr key={s.id} data-source-state={state}><td>{s.name}</td><td>{state}{!s.enabled&&state==="Unavailable"?" · paused":""}</td><td className="whitespace-nowrap">{validHealthDate(s.last_success_at)?formatDate(s.last_success_at!,"UTC",true):"—"}</td><td className="whitespace-nowrap">{validHealthDate(s.last_fetched_at)?formatDate(s.last_fetched_at!,"UTC",true):"—"}</td><td className="whitespace-nowrap">{s.enabled&&s.collection_permitted&&validHealthDate(s.next_run_at)?formatDate(s.next_run_at!,"UTC",true):"—"}</td><td>{s.articles_collected}</td><td>{s.consecutive_failures}</td><td className="max-w-64 break-words text-xs">{safeSourceError(s.last_error)}</td></tr>})}
        {(sources??[]).length===0&&<tr><td colSpan={8} className="p-6 text-center text-muted">No sources configured.</td></tr>}
        </tbody></table></div>}
      </Card>
      <Card title="Broker and market data coverage">
        <div className="overflow-x-auto"><table className="table-clean"><thead><tr><th>Coverage</th><th>Recorded result</th></tr></thead><tbody>
        <tr><td>Broker profiles</td><td>{count(brokerTotal)} records · {count(brokerChecks)} dated checks · {count(brokerLogos)} logos · {count(brokerDeposits)} deposits</td></tr>
        <tr><td>Regulatory records</td><td>{count(regTotal)} records · {count(regChecked)} recorded checks within 90 days · {count(regMissing)} without licence number</td></tr>
        <tr><td>Promotions</td><td>{count(offers)} recorded · {count(expiredOffers)} active records past expiry</td></tr>
        <tr><td>Economic calendar</td><td>{CALENDAR_CURRENCIES.length} currencies · {events.length} scheduled entries · {events.filter(e=>e.actual||e.previous||e.revisedPrevious).length} entries with release values · reminder source checked {ECONOMIC_SCHEDULE_CHECKED}</td></tr>
        </tbody></table></div><p className="text-xs text-muted">Recorded checks are not complete-profile approvals or current regulatory guarantees. An active record past expiry must not be shown as a current offer.</p>
      </Card>
      <Card title="Financial observations">
        <div className="overflow-x-auto"><table className="table-clean"><thead><tr><th>Dataset</th><th>Records</th><th>Latest period</th><th>Collection timestamp for latest period (UTC)</th><th>Age check</th></tr></thead><tbody>
        {observationRows.map(({name,result,days})=>{const row=Array.isArray(result.data)?result.data[0]:null;return <tr key={name}><td>{name}</td><td>{count(result)}</td><td>{row?.period??"Unavailable"}</td><td>{row&&validHealthDate(row.fetched_at??null)?formatDate(row.fetched_at,"UTC",true):"Unavailable"}</td><td>{observationStatus(result,days)}</td></tr>})}
        </tbody></table></div>
        <p className="text-xs text-muted">Latest-period age checks use dataset-specific thresholds (FX 5 days, positioning and BIS 14, ECB macro 45, World Bank annual 730). They are not live quote or full-series accuracy certificates.</p>
      </Card>
      <Card title="Macro collection monitoring">
        {macroHealth.error?<p role="alert">Macro source monitoring unavailable.</p>:<div className="overflow-x-auto"><table className="table-clean"><thead><tr><th>Provider</th><th>Last success</th><th>Last attempt</th><th>Latest failure</th></tr></thead><tbody>{(macroHealth.data??[]).map(s=><tr key={s.provider}><td>{s.provider}</td><td>{validHealthDate(s.last_success)?formatDate(s.last_success,"UTC",true):"Unavailable"}</td><td>{validHealthDate(s.last_attempt)?formatDate(s.last_attempt,"UTC",true):"Unavailable"}</td><td>{safeSourceError(s.last_error)}</td></tr>)}{!macroHealth.data?.length&&<tr><td colSpan={4}>No source history recorded.</td></tr>}</tbody></table></div>}
      </Card>
      <Card title="Recent application errors">
        <table className="table-clean"><thead><tr><th>When</th><th>Level</th><th>Source</th><th>Message</th></tr></thead>
          <tbody>{(errors ?? []).map((e) => <tr key={e.id}><td className="whitespace-nowrap text-muted">{formatDate(e.created_at, "UTC", true)}</td><td>{e.level}</td><td className="font-mono text-xs">{"Application"}</td><td className="text-xs">{"Details withheld; inspect secured server logs."}</td></tr>)}
            {(errors ?? []).length === 0 && <tr><td colSpan={4} className="p-6 text-center text-muted">No errors logged.</td></tr>}</tbody></table>
      </Card>
    </div>
  );
}
