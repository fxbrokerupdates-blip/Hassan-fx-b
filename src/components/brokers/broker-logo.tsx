"use client";
import Image from "next/image";
import {useState} from "react";
import {safeCardImage} from "@/lib/home-card-policy";
export function BrokerLogo({name,url}:{name:string;url:string|null}){
 const [failed,setFailed]=useState<string|null>(null);
 return <span className="grid size-20 shrink-0 place-items-center overflow-hidden rounded-xl bg-white">{url&&safeCardImage(url)&&failed!==url?<Image src={url} alt={name+" logo"} width={80} height={80} className="object-contain" onError={()=>setFailed(url)}/>:<span data-broker-logo-fallback role="img" aria-label={name+" logo unavailable"} className="grid size-full place-content-center gap-1 text-center text-navy-800"><span aria-hidden="true" className="font-display text-xl font-bold tracking-wide">{name.trim().split(/\s+/).map(w=>w.slice(0,1)).join("").length>1?name.trim().split(/\s+/).map(w=>w.slice(0,1)).join("").slice(0,3).toUpperCase():name.slice(0,3).toUpperCase()}</span><span aria-hidden="true" className="text-[9px]">Logo unavailable</span></span>}</span>;
}
