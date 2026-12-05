"use client";
import {useEffect,useRef,useSyncExternalStore} from "react";
import {usePathname} from "next/navigation";
import {getConsent,setConsent} from "@/lib/analytics/client";
import {ga4Path} from "@/lib/analytics/ga4-policy";
const KEY="fxbu_ga4_consent_v1";
function read(){try{return localStorage.getItem(KEY)==="granted"&&getConsent()==="granted";}catch{return false;}}
function subscribe(cb:()=>void){
 const update=()=>{if(getConsent()==="denied"){try{localStorage.removeItem(KEY);}catch{}}cb();};
 window.addEventListener("storage",update);window.addEventListener("fxbu:consent",update);window.addEventListener("fxbu:ga4-consent",update);
 return ()=>{window.removeEventListener("storage",update);window.removeEventListener("fxbu:consent",update);window.removeEventListener("fxbu:ga4-consent",update);};
}
function choose(value:boolean){
 try{
  if(value&&getConsent()==="granted"){localStorage.setItem(KEY,"granted");}
  else localStorage.removeItem(KEY);
 }catch{/* storage denied: remain disabled */}
 window.dispatchEvent(new Event("fxbu:ga4-consent"));
}
function useGa4Consent(){return useSyncExternalStore(subscribe,read,()=>false);}
export function Ga4Tracker({enabled}:{enabled:boolean}){
 const path=usePathname(),consent=useGa4Consent();
 const session=useRef<{clientId:string;sessionId:number}|null>(null),last=useRef<string|null>(null);
 useEffect(()=>{
  if(!enabled||!consent){session.current=null;last.current=null;return;}
  const label=ga4Path(path);
  if(!label){last.current=null;return;}
  if(last.current===path)return;
  if(!read())return;
  if(!session.current){
   const bits=crypto.getRandomValues(new Uint32Array(2));
   session.current={clientId:bits[0]+"."+bits[1],sessionId:Math.floor(Date.now()/1000)};
  }
  last.current=path;
  const controller=new AbortController();
  const stop=()=>{if(!read())controller.abort();};
  window.addEventListener("fxbu:consent",stop);window.addEventListener("fxbu:ga4-consent",stop);window.addEventListener("storage",stop);
  void fetch("/api/analytics/ga4",{method:"POST",credentials:"omit",referrerPolicy:"no-referrer",headers:{"content-type":"application/json"},body:JSON.stringify({path:label,...session.current,consent:true}),signal:controller.signal}).catch(()=>undefined);
  return ()=>{window.removeEventListener("fxbu:consent",stop);window.removeEventListener("fxbu:ga4-consent",stop);window.removeEventListener("storage",stop);controller.abort();};
 },[enabled,consent,path]);
 return null;
}
export function Ga4PrivacyChoices({enabled}:{enabled:boolean}){
 const accepted=useGa4Consent();
 const firstParty=useSyncExternalStore(subscribe,getConsent,()=>null);
 return <section aria-label="Google Analytics preferences" className="card-plain p-4 mt-5 space-y-3"><h2 className="font-semibold">Optional Google Analytics</h2><p className="text-sm text-muted">When separately enabled and accepted, Google Analytics receives limited public page categories and a random temporary browser identifier. No account identifiers, search terms, private workspace data or advertising signals are sent. First-party browser analytics permission is required, but does not by itself authorize Google. You can withdraw permission here at any time.</p><p role="status" className="text-sm">{!enabled?"Google Analytics is not configured for this environment.":accepted?"Google Analytics permitted.":"Google Analytics not permitted."}</p><div className="flex flex-wrap gap-2">{firstParty!=="granted"&&<button type="button" className="btn-outline px-3 py-2" onClick={()=>setConsent("granted")}>Allow first-party browser analytics</button>}{firstParty==="granted"&&<button type="button" className="btn-outline px-3 py-2" onClick={()=>setConsent("denied")}>Essential only</button>}{enabled&&!accepted&&firstParty==="granted"&&<button type="button" className="btn-outline px-3 py-2" onClick={()=>choose(true)}>Allow Google Analytics</button>}<button type="button" className="btn-outline px-3 py-2" onClick={()=>choose(false)}>Reject or withdraw Google Analytics</button></div></section>;
}
