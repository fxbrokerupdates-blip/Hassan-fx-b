"use client";
import {useSyncExternalStore} from "react";
import {calendarNow,synchronizeCalendarClock} from "@/lib/data/calendar-clock";
// One shared clock for all rows; no per-event polling or network requests.
let current:number|null=null;
let timer:ReturnType<typeof setInterval>|undefined;
let syncTimer:ReturnType<typeof setInterval>|undefined;
let syncing:AbortController|undefined;
function sync(){if(document.visibilityState!=="visible"||syncing)return;const c=new AbortController();syncing=c;const timeout=setTimeout(()=>c.abort(),3500);void synchronizeCalendarClock(c.signal).then(()=>tick()).catch(()=>undefined).finally(()=>{clearTimeout(timeout);if(syncing===c)syncing=undefined;});}
function resume(){tick();sync();}
const listeners=new Set<()=>void>();
function tick(){current=calendarNow();for(const listener of listeners)listener();}
function subscribe(listener:()=>void){
 listeners.add(listener);
 if(timer===undefined){current=calendarNow();timer=setInterval(tick,1000);syncTimer=setInterval(sync,300000);document.addEventListener("visibilitychange",resume);sync();}
 return ()=>{listeners.delete(listener);if(!listeners.size&&timer!==undefined){clearInterval(timer);clearInterval(syncTimer);timer=undefined;syncTimer=undefined;syncing?.abort();syncing=undefined;document.removeEventListener("visibilitychange",resume);current=null;}};
}
const snapshot=()=>current;
const serverSnapshot=()=>null;
export function EventCountdown({utc,compact=false}:{utc:string|null;compact?:boolean}){
 const now=useSyncExternalStore(subscribe,snapshot,serverSnapshot);
 const target=utc?Date.parse(utc):NaN;
 if(!Number.isFinite(target))return <span className="fx-v2-source">Scheduled time not available.</span>;
 if(now!==null&&target<=now)return <span className="fx-v2-source">Awaiting Result · release not confirmed.</span>;
 const seconds=now===null?null:Math.max(0,Math.ceil((target-now)/1000));
 const pad=(n:number)=>String(n).padStart(2,"0");
 const urgent=seconds!==null&&seconds<=60;
 const items=[["Days",seconds===null?null:Math.floor(seconds/86400)],["Hours",seconds===null?null:Math.floor(seconds%86400/3600)],["Minutes",seconds===null?null:Math.floor(seconds%3600/60)],["Seconds",seconds===null?null:seconds%60]] as const;
 if(compact)return <span className="whitespace-nowrap tabular-nums" aria-label="Time until scheduled release" data-final-minute={urgent} style={urgent?{color:"#ef4444",fontWeight:600}:undefined}>{seconds===null?"—":(seconds>=86400?Math.floor(seconds/86400)+"d ":"")+pad(Math.floor(seconds%86400/3600))+":"+pad(Math.floor(seconds%3600/60))+":"+pad(seconds%60)}</span>;
 return <div className="fx-v2-event-countdown" aria-label="Time until scheduled release" data-final-minute={urgent}>{items.map(([label,v])=><div key={label}><strong style={urgent?{color:"#ef4444"}:undefined}>{v===null?"—":pad(v)}</strong><small>{label}</small></div>)}</div>
}
