"use client";
import {useState,useTransition} from "react";
import {BellOff,BellRing} from "lucide-react";
import {toggleBrokerNotifyAction} from "@/app/dashboard/actions";
export function BrokerNotifyButton({brokerId,notify}:{brokerId:string;notify:boolean}){
  const [pending,start]=useTransition();
  const [error,setError]=useState("");
  return <div className="flex flex-col gap-1"><button type="button" className="btn-ghost h-9 px-3 text-sm ring-1 ring-white/10" aria-label={notify?"Turn off notifications":"Turn on notifications"} disabled={pending} onClick={()=>{setError("");start(async()=>{try{const r=await toggleBrokerNotifyAction(brokerId,!notify);if(!r.ok)setError(r.error??"Could not update broker notifications.");}catch{setError("Could not update broker notifications.");}});}}>{notify?<><BellRing className="size-4 text-gold-400"/>Notifications on</>:<><BellOff className="size-4"/>Notifications off</>}</button>{error&&<p role="alert" className="text-xs text-amber-300">{error}</p>}</div>;
}
