"use client";
import {useEffect,useState} from "react";
import Image from "next/image";
import {sessions,sessionStatus,countdown} from "@/lib/trading/sessions";
export function MarketSessions(){
 const [now,setNow]=useState<number|null>(null);
 useEffect(()=>{const update=()=>setNow(Date.now());const first=setTimeout(update,0);const timer=setInterval(update,1000);return()=>{clearTimeout(first);clearInterval(timer);};},[]);
 return <section aria-label="Market sessions" className="rounded-xl border border-white/10 bg-navy-900 p-4 space-y-3"><div><h2 className="font-semibold text-white">Market sessions</h2><p className="text-xs text-white/60">Indicative FX weekday sessions in local market time, adjusted for daylight saving. Holidays, broker hours and venue closures are not included.</p></div><div className="grid grid-cols-2 gap-3 lg:grid-cols-4">{sessions.map(s=>{const status=now===null?null:sessionStatus(now,s);return <div key={s.name} className="rounded-lg border border-white/10 p-3 fx-v2-session-card"><Image className="fx-v2-session-art" src={"/images/premium-v2/raster/session-"+s.name.toLowerCase().replaceAll(" ","-")+".webp"} width={90} height={45} alt=""/><p className="font-semibold">{s.name}</p><p className="text-xs text-white/60">{String(s.open).padStart(2,"0")}:00–{String(s.close).padStart(2,"0")}:00 local</p><p className={status?.open?"text-emerald-300":"text-white/70"}>{status?(status.open?"Open":"Closed"):"Loading clock"}</p><p className="text-xs tabular-nums text-white/70">{status&&now!==null?(status.open?"Closes in ":"Opens in ")+countdown(status.nextChange-now):"—"}</p></div>})}</div></section>;
}
