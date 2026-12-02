import "server-only";
import {events,ECONOMIC_SCHEDULE_CHECKED,upcomingEconomicReminders} from "@/lib/data/economic-events";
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
 return {economic_reminders:reminders.length,economic_reminder_recipients:recipients};
}
