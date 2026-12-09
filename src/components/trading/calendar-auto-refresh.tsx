"use client";
import {useEffect} from "react";
import {useRouter} from "next/navigation";
/** Refresh only the app-router server data, not the browser document.
 * This is bounded fallback polling, not a live economic release stream. */
export function CalendarAutoRefresh(){
 const router=useRouter();
 useEffect(()=>{
  let last=Date.now();
  const refresh=()=>{
   if(document.visibilityState!=="visible"||!navigator.onLine||Date.now()-last<60000)return;
   last=Date.now();
   router.refresh();
  };
  const timer=window.setInterval(refresh,60000);
  document.addEventListener("visibilitychange",refresh);
  window.addEventListener("online",refresh);
  return ()=>{window.clearInterval(timer);document.removeEventListener("visibilitychange",refresh);window.removeEventListener("online",refresh);};
 },[router]);
 return <p className="text-xs text-muted">Visible calendar checks stored data about once per minute. Source publication and collection may be slower.</p>;
}
