"use client";
import Image from "next/image";
import {useState} from "react";
import {Building2} from "lucide-react";
import {safeCardImage} from "@/lib/home-card-policy";
export function BrokerLogo({name,url}:{name:string;url:string|null}){
 const [failed,setFailed]=useState<string|null>(null);
 return <span className="grid size-20 shrink-0 place-items-center overflow-hidden rounded-xl bg-white">{url&&safeCardImage(url)&&failed!==url?<Image src={url} alt={name+" logo"} width={80} height={80} className="object-contain" onError={()=>setFailed(url)}/>:<Building2 className="size-10 text-navy-800" role="img" aria-label={name+" logo unavailable"}/>}</span>;
}
