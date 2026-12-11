"use client";
import {useState} from "react";
import {useRouter} from "next/navigation";
import {CALENDAR_CURRENCIES,CALENDAR_IMPACTS,CALENDAR_ZONES} from "@/lib/data/economic-events";
const storageKey="fx-economic-calendar-filters-v1";
const favoriteKey="fx-economic-calendar-favorites-v1";
const allowedWindows=["all","yesterday","today","tomorrow","last_week","week","next_week","month","next_month","custom"];
function normalize(raw:string){
 const src=new URLSearchParams(raw),p=new URLSearchParams();
 const range=src.get("range"),window=src.get("window"),tz=src.get("tz");
 if(range==="all"||range==="upcoming")p.set("range",range);
 if(window&&allowedWindows.includes(window))p.set("window",window);
 if(tz&&Object.hasOwn(CALENDAR_ZONES,tz))p.set("tz",tz);
 for(const k of ["from","to"]){const d=src.get(k);if(d&&/^\d{4}-\d{2}-\d{2}$/.test(d))p.set(k,d);}
 p.set("exact","1");
 for(const c of CALENDAR_CURRENCIES)if(src.getAll("currency").includes(c))p.append("currency",c);
 for(const i of CALENDAR_IMPACTS)if(src.getAll("impact").includes(i))p.append("impact",i);
 return p;
}
export function CalendarPreferences({basePath,current,selectedKey}:{basePath:string;current:string;selectedKey?:string}){
 const router=useRouter(),[message,setMessage]=useState("");
 const go=(p:URLSearchParams)=>router.push((basePath==="/dashboard/calendar"?basePath:"/economic-calendar")+"?"+p.toString());
 const action=(fn:()=>void)=>{try{fn();}catch{setMessage("Browser storage is unavailable.");}};
 function save(){action(()=>{localStorage.setItem(storageKey,normalize(current).toString());setMessage("Filters saved on this browser.");});}
 function restore(){action(()=>{const s=localStorage.getItem(storageKey);if(!s||s.length>2000){setMessage("No saved filters.");return;}go(normalize(s));setMessage("Saved filters restored.");});}
 function localZone(){
  const tz=Intl.DateTimeFormat().resolvedOptions().timeZone;
  if(!Object.hasOwn(CALENDAR_ZONES,tz)){setMessage("Local time zone is not in the supported list. Select a time zone manually.");return;}
  const p=normalize(current);p.set("tz",tz);go(p);setMessage("Local time zone applied.");
 }
 function favorites():string[]{const raw=localStorage.getItem(favoriteKey);if(!raw||raw.length>40000)return [];const items:unknown=JSON.parse(raw);return Array.isArray(items)?items.filter((x):x is string=>typeof x==="string"&&x.length<=240).slice(0,50):[];}
 function favorite(){if(!selectedKey||selectedKey.length>240)return;action(()=>{const old=favorites(),has=old.includes(selectedKey),next=has?old.filter(x=>x!==selectedKey):[selectedKey,...old].slice(0,50);localStorage.setItem(favoriteKey,JSON.stringify(next));setMessage(has?"Selected event removed from favorites.":"Selected event saved to favorites.");});}
 function showFavorites(){action(()=>{const items=favorites();setMessage(items.length?items.join(" • "):"No favorite events saved.");});}
 return <div className="space-y-2"><div className="flex flex-wrap gap-2"><button type="button" className="btn-outline px-3 py-2 text-xs" onClick={save}>Save filters</button><button type="button" className="btn-outline px-3 py-2 text-xs" onClick={restore}>Load filters</button><button type="button" className="btn-outline px-3 py-2 text-xs" onClick={localZone}>Use local time</button>{selectedKey&&<button type="button" className="btn-outline px-3 py-2 text-xs" onClick={favorite}>Toggle selected favorite</button>}<button type="button" className="btn-outline px-3 py-2 text-xs" onClick={showFavorites}>View favorites</button></div><p className="text-xs text-muted break-words" role="status">{message}</p></div>;
}
