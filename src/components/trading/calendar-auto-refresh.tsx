"use client";
import {useEffect} from "react";
import {useRouter} from "next/navigation";
import {createSupabaseBrowser} from "@/lib/supabase/client";
/** Receive only database invalidation signals. Keep bounded polling as fallback. */
export function CalendarAutoRefresh({realtimeEnabled}:{realtimeEnabled:boolean}){
 const router=useRouter();
 useEffect(()=>{
  let last=Date.now(),pending:ReturnType<typeof setTimeout>|undefined,dirty=false;
  const refresh=(force=false)=>{
   if(document.visibilityState!=="visible"||!navigator.onLine)return;
   if(Date.now()-last<(force?2000:60000))return;
   last=Date.now();dirty=false;router.refresh();
  };
  const changed=()=>{
   dirty=true;
   if(pending!==undefined)return;
   pending=setTimeout(()=>{pending=undefined;refresh(true);},Math.max(100,2000-(Date.now()-last)));
  };
  const resume=()=>refresh(dirty);
  const timer=window.setInterval(()=>refresh(dirty),60000);
  document.addEventListener("visibilitychange",resume);
  window.addEventListener("online",resume);
  const client=realtimeEnabled?createSupabaseBrowser():null;
  const channel=client?.channel("economic-calendar-version").on("postgres_changes",{event:"UPDATE",schema:"public",table:"economic_calendar_version",filter:"id=eq.1"},changed).subscribe(status=>{if(status==="SUBSCRIBED")changed();});
  return ()=>{window.clearInterval(timer);if(pending!==undefined)clearTimeout(pending);document.removeEventListener("visibilitychange",resume);window.removeEventListener("online",resume);if(channel)void client?.removeChannel(channel);};
 },[router,realtimeEnabled]);
 return <p className="text-xs text-muted">Stored data updates on change signals when available, with a one-minute fallback. Source publication and collection may be slower.</p>;
}
