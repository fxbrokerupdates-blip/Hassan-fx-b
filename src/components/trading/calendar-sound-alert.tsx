"use client";
import {useEffect,useRef,useState} from "react";
import {calendarNow} from "@/lib/data/calendar-clock";
export function CalendarSoundAlert({utc}:{utc:string|null}){
 const [enabled,setEnabled]=useState(false);
 const [message,setMessage]=useState("");
 const audio=useRef<AudioContext|null>(null);
 const alerted=useRef(new Set<string>());
 const generation=useRef(0);
 const target=utc?Date.parse(utc):NaN;
 async function toggle(){
  if(enabled){generation.current++;setEnabled(false);setMessage("Sound alerts off.");return;}
  const request=++generation.current;
  try{
   const context=audio.current??new AudioContext();
   audio.current=context;
   await context.resume();
   if(generation.current!==request)return;
   setEnabled(true);setMessage("Sound on for the next scheduled major event.");
  }catch{if(generation.current===request)setMessage("Audio unavailable in this browser.");}
 }
 useEffect(()=>{
  if(!enabled||!utc||!Number.isFinite(target))return;
  const check=()=>{
   const remaining=target-calendarNow();
   const context=audio.current;
   if(remaining<=0||remaining>10000||document.visibilityState!=="visible"||alerted.current.has(utc)||!context||context.state!=="running")return;
   alerted.current.add(utc);
   const oscillator=context.createOscillator(),gain=context.createGain();
   oscillator.type="sine";oscillator.frequency.value=660;
   gain.gain.setValueAtTime(0.06,context.currentTime);
   gain.gain.exponentialRampToValueAtTime(0.001,context.currentTime+0.35);
   oscillator.connect(gain);gain.connect(context.destination);
   oscillator.onended=()=>{oscillator.disconnect();gain.disconnect();};
   oscillator.start();oscillator.stop(context.currentTime+0.35);
   setMessage("Scheduled release within 10 seconds; actual result not yet confirmed.");
  };
  check();
  const timer=window.setInterval(check,250);
  document.addEventListener("visibilitychange",check);
  return ()=>{window.clearInterval(timer);document.removeEventListener("visibilitychange",check);};
 },[enabled,utc,target]);
 useEffect(()=>()=>{generation.current++;void audio.current?.close().catch(()=>undefined);audio.current=null;},[]);
 return <div className="mt-2"><button type="button" className="btn-outline px-3 py-2 text-xs" aria-pressed={enabled} onClick={()=>void toggle()}>{enabled?"Sound alert: On":"Sound alert: Off"}</button><p className="text-xs text-muted" role="status">{message||"Optional alert within 10 seconds, while this page is visible."}</p></div>;
}
