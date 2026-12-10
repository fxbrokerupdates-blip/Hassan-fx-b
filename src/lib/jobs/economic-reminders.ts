import "server-only";
import {events,ECONOMIC_SCHEDULE_CHECKED,upcomingEconomicReminders,economicEventKey,personalEconomicCandidates} from "@/lib/data/economic-events";
import {officialReminderBatches,BLS_FEED,BEA_FEED,type CollectedEvent} from "@/lib/data/bls-calendar";
import type {SupabaseClient} from "@supabase/supabase-js";
export async function dispatchEconomicReminders(db:SupabaseClient,now=new Date()){
 const [collection,health]=await Promise.all([db.from("economic_calendar_collected").select("provider,uid,reference,name,event_date,event_utc,sequence,cancelled,impact,checked_at").gte("event_date",new Date(now.getTime()-100*86400000).toISOString().slice(0,10)).lte("event_date",new Date(now.getTime()+100*86400000).toISOString().slice(0,10)).limit(1000),db.from("economic_calendar_source_health").select("source,last_success,last_status").in("source",["BLS","BEA"])]);
 // During staged deployment, never dispatch an official-provider fallback if its live schedule cannot be inspected.
 const available=!collection.error&&!health.error;
 const collected:(CollectedEvent&{checkedAt:string})[]=available?(collection.data??[]).map(c=>({provider:c.provider,uid:c.uid,reference:c.reference,name:c.name,date:c.event_date,utc:c.event_utc,sequence:c.sequence,cancelled:c.cancelled,impact:c.impact,checkedAt:c.checked_at,currency:"USD",url:c.provider==="BEA"?BEA_FEED:BLS_FEED})):[];
 const batches=officialReminderBatches(available?events:events.filter(e=>e.provider!=="BLS"&&e.provider!=="BEA"),ECONOMIC_SCHEDULE_CHECKED,collected,available?(health.data??[]).map(h=>({source:h.source,lastSuccess:h.last_success,status:h.last_status})):[],now);
 const reminders=batches.flatMap(({rows,checked})=>upcomingEconomicReminders(rows,checked,now));
 let recipients=0;
 for(const reminder of reminders){
  const {error:enqueueError}=await db.from("notifications").upsert(reminder,{onConflict:"dedupe_key",ignoreDuplicates:true});
  if(enqueueError)throw new Error("Economic reminder enqueue failed");
  const {data:existing,error:readError}=await db.from("notifications").select("id,status").eq("dedupe_key",reminder.dedupe_key).single();
  if(readError||!existing)throw new Error("Economic reminder lookup failed");
  if(existing.status!=="draft")continue;
  const {data:count,error:deliveryError}=await db.rpc("deliver_notification",{p_notification:existing.id});
  if(deliveryError)throw new Error("Economic reminder delivery failed");
  recipients+=Number(count??0);
 }
 let personalRecipients=0;
 for(const {rows,checked} of batches)for(const event of personalEconomicCandidates(rows,checked,now)){
  const {data,error}=await db.rpc("dispatch_personal_economic_event",{p_event_key:economicEventKey(event),p_currency:event.currency,p_impact:event.impact,p_event_utc:event.utc,p_checked:checked,p_title:(event.currency+" scheduled: "+event.name).slice(0,160),p_body:event.impact+"-impact schedule reminder: "+event.utc+" (UTC). Official source: "+event.provider+". Snapshot checked "+checked+". Release times may change; no actual result or price signal is implied."});
  if(error)throw new Error("Personal economic reminder dispatch failed");
  personalRecipients+=Number(data??0);
 }
 return {economic_reminders:reminders.length,economic_reminder_recipients:recipients+personalRecipients,personal_economic_recipients:personalRecipients};
}
