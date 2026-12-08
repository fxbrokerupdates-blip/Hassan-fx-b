import EconomicCalendar from "@/app/(public)/economic-calendar/page";
import type {RawParams} from "@/lib/params";
import {requireUser} from "@/lib/auth";
import {createSupabaseServer} from "@/lib/supabase/server";
import {economicEventKey,events} from "@/lib/data/economic-events";
import {redirect} from "next/navigation";
export const metadata={title:"Economic Calendar"};
const URL="/dashboard/calendar";
const currencies=["USD","EUR","GBP","JPY","CHF","AUD","CAD","NZD","CNY"];
const impacts=["High","Medium"];
async function save(form:FormData){"use server";
 const viewer=await requireUser(URL);
 if(viewer.profile?.status!=="active"||!viewer.profile.email_verified_at)redirect(URL+"?alert_preferences=failed");
 const selected=(key:string,allowed:string[])=>[...new Set(form.getAll(key).map(String))].filter(x=>allowed.includes(x));
 const lead=Number(form.get("lead_minutes"));
 if(![15,30,60].includes(lead))redirect(URL+"?alert_preferences=failed");
 const db=await createSupabaseServer();
 const {data,error}=await db.from("economic_alert_preferences").upsert({user_id:viewer.id,enabled:form.get("enabled")==="on",currencies:selected("currencies",currencies),impacts:selected("impacts",impacts),event_keys:selected("event_keys",events.filter(e=>e.utc).map(economicEventKey)).slice(0,50),lead_minutes:lead,updated_at:new Date().toISOString()},{onConflict:"user_id"}).select("user_id").single();
 redirect(URL+"?alert_preferences="+(error||!data?"failed":"saved"));
}
export default async function Page(props:{searchParams:Promise<RawParams>}){
 const viewer=await requireUser(URL);const db=await createSupabaseServer();
 const {data,error}=await db.from("economic_alert_preferences").select("*").eq("user_id",viewer.id).maybeSingle();
 const params=await props.searchParams;const p=data;
 const upcoming=events.filter(e=>e.utc&&Date.parse(e.utc)>Date.now());
 return <div className="fx-member-embedded"><div className="card-plain p-4 mb-4"><h2 className="section-title">Personal economic reminders</h2><p className="text-xs text-muted">Choose the schedule alerts you want. In-app only; delivery depends on source freshness, scheduler availability and your trading notification preference.</p>{params.alert_preferences==="saved"&&<p role="status">Reminder preferences saved.</p>}{params.alert_preferences==="failed"&&<p role="alert">Could not save reminder preferences.</p>}{error?<p role="status">Personal reminder settings are unavailable.</p>:<details open={params.alert_preferences==="saved"}><summary className="cursor-pointer py-2">Manage reminder preferences</summary><form action={save} className="grid gap-3"><label className="flex gap-2"><input name="enabled" type="checkbox" aria-label="Enable personal reminders" defaultChecked={p?.enabled??true}/>Enable personal reminders</label><fieldset><legend className="text-sm">Currencies</legend><div className="flex flex-wrap gap-3">{currencies.map(c=><label key={c} className="flex gap-1"><input type="checkbox" name="currencies" aria-label={c} value={c} defaultChecked={(p?.currencies??["USD","EUR"]).includes(c)}/>{c}</label>)}</div></fieldset><fieldset><legend className="text-sm">Impact levels</legend><div className="flex gap-3">{impacts.map(i=><label key={i} className="flex gap-1"><input type="checkbox" name="impacts" aria-label={i} value={i} defaultChecked={(p?.impacts??["High"]).includes(i)}/>{i}</label>)}</div></fieldset><label>Remind me before event<select name="lead_minutes" className="input mt-1" defaultValue={p?.lead_minutes??30}>{[15,30,60].map(m=><option key={m} value={m}>{m} minutes</option>)}</select></label><fieldset><legend>Specific upcoming events (optional)</legend><p className="text-xs text-muted">No specific events selected means all events matching your currency and impact filters.</p>{upcoming.map(e=><label key={economicEventKey(e)} className="flex items-start gap-2 py-1 text-sm"><input name="event_keys" type="checkbox" aria-label={`${e.currency} ${e.name} ${e.date}`} value={economicEventKey(e)} defaultChecked={(p?.event_keys??[]).includes(economicEventKey(e))}/>{e.currency} · {e.name} · {e.date}</label>)}</fieldset><button className="btn-gold px-4 py-2">Save reminder preferences</button></form></details>}</div><EconomicCalendar {...props} basePath="/dashboard/calendar"/></div>;
}
