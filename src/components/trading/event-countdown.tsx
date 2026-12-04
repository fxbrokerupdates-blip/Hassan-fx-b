"use client";
import {useEffect,useState} from "react";
export function EventCountdown({utc}:{utc:string|null}){
 const [now,setNow]=useState<number|null>(null);
 useEffect(()=>{const first=setTimeout(()=>setNow(Date.now()),0),timer=setInterval(()=>setNow(Date.now()),1000);return()=>{clearTimeout(first);clearInterval(timer)}},[]);
 const target=utc?Date.parse(utc):NaN;
 if(!Number.isFinite(target))return <p className="fx-v2-source">Scheduled time not available.</p>;
 if(now!==null&&target<=now)return <p className="fx-v2-source">Scheduled time passed; release not confirmed.</p>;
 const seconds=now===null?null:Math.max(0,Math.floor((target-now)/1000));
 const items=[["Days",seconds===null?null:Math.floor(seconds/86400)],["Hours",seconds===null?null:Math.floor(seconds%86400/3600)],["Minutes",seconds===null?null:Math.floor(seconds%3600/60)],["Seconds",seconds===null?null:seconds%60]] as const;
 return <div className="fx-v2-event-countdown" aria-label="Time until scheduled release">{items.map(([label,v])=><div key={label}><strong>{v===null?"—":String(v).padStart(2,"0")}</strong><small>{label}</small></div>)}</div>
}
