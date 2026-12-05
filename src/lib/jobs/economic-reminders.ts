import "server-only";
import {events,ECONOMIC_SCHEDULE_CHECKED,upcomingEconomicReminders,economicEventKey,personalEconomicCandidates} from "@/lib/data/economic-events";
import type {SupabaseClient} from "@supabase/supabase-js";
export async function dispatchEconomicReminders(db:SupabaseClient,now=new Date()){
 const rows=events,checked=ECONOMIC_SCHEDULE_CHECKED;
 const reminders=upcomingEconomicReminders(rows,checked,now);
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
 for(const event of personalEconomicCandidates(rows,checked,now)){
  const {data,error}=await db.rpc("dispatch_personal_economic_event",{p_event_key:economicEventKey(event),p_currency:event.currency,p_impact:event.impact,p_event_utc:event.utc,p_checked:checked,p_title:(event.currency+" scheduled: "+event.name).slice(0,160),p_body:event.impact+"-impact schedule reminder: "+event.utc+" (UTC). Official source: "+event.provider+". Snapshot checked "+checked+". Release times may change; no actual result or price signal is implied."});
  if(error)throw new Error("Personal economic reminder dispatch failed");
  personalRecipients+=Number(data??0);
 }
 return {economic_reminders:reminders.length,economic_reminder_recipients:recipients+personalRecipients,personal_economic_recipients:personalRecipients};
}
