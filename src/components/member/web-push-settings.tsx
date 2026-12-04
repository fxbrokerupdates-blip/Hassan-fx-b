"use client";
import {useEffect,useState} from "react";
import {useRouter} from "next/navigation";
type Config={available:boolean;publicKey?:string|null;count:number};
const supported=()=>typeof window!=="undefined"&&window.isSecureContext&&"Notification" in window&&"serviceWorker" in navigator&&"PushManager" in window;
async function getConfig():Promise<Config>{const res=await fetch("/api/push",{cache:"no-store"});if(!res.ok)throw Error("Unavailable");return res.json();}
async function post(body:object){const res=await fetch("/api/push",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(body)});if(!res.ok)throw Error("Browser push settings could not be saved (HTTP "+res.status+").");}
function deadline<T>(work:Promise<T>,ms:number,label:string):Promise<T>{return new Promise((resolve,reject)=>{const timer=setTimeout(()=>reject(Error(label)),ms);work.then(v=>{clearTimeout(timer);resolve(v);},e=>{clearTimeout(timer);reject(e);});});}
function decode(key:string){const padded=(key+"=".repeat((4-key.length%4)%4)).replace(/-/g,"+").replace(/_/g,"/");return Uint8Array.from(atob(padded),c=>c.charCodeAt(0));}
export function WebPushSettings(){
 const router=useRouter();const [config,setConfig]=useState<Config|null>(null),[busy,setBusy]=useState(false),[message,setMessage]=useState(""),[browserSupported,setBrowserSupported]=useState(false);
 useEffect(()=>{let active=true;getConfig().then(c=>{if(active){setBrowserSupported(supported());setConfig(c);}}).catch(()=>{if(active){setBrowserSupported(supported());setConfig({available:false,count:0});}});return ()=>{active=false;};},[]);
 async function change(mode:"register"|"remove"|"all"){
  setBusy(true);setMessage("");
  try{
   if(mode==="register"){
    if(!config?.available||!config.publicKey||!supported())throw Error("Browser push is unavailable.");
    if(await Notification.requestPermission()!=="granted")throw Error("Browser permission was not granted.");
    await deadline(navigator.serviceWorker.register("/sw.js",{scope:"/"}),10000,"Service worker registration timed out.");
    const reg=await deadline(navigator.serviceWorker.ready,15000,"Service worker activation timed out.");
    let sub=await reg.pushManager.getSubscription();
    const created=!sub;
    if(!sub){try{sub=await deadline(reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:decode(config.publicKey)}),25000,"Push service subscription timed out.");}catch(e){if(e instanceof DOMException)throw Error("Browser push subscription failed ("+e.name+"). Check browser push service connectivity and permission.");throw e;}}
    const value=sub.toJSON();
    try{await post({action:"register",endpoint:value.endpoint,p256dh:value.keys?.p256dh,auth:value.keys?.auth});}catch(e){if(created)await sub.unsubscribe().catch(()=>false);throw e;}
    setMessage("Browser notifications enabled.");
   }else{
    const reg=supported()?await navigator.serviceWorker.getRegistration("/"):null;
    const sub=reg?await reg.pushManager.getSubscription():null;
    if(mode==="all")await post({action:"all"});
    else if(sub)await post({action:"remove",endpoint:sub.endpoint});
    if(sub)await sub.unsubscribe();
    setMessage(mode==="all"?"All devices disabled for this account.":"Notifications disabled on this browser.");
   }
   setConfig(await getConfig());router.refresh();
  }catch(e){setMessage(e instanceof Error?e.message:"Browser push could not be changed.");}finally{setBusy(false);}
 }
 return <div className="mt-4 space-y-3 border-t border-white/10 pt-4"><h4 className="font-semibold">Browser notification devices</h4><p className="text-sm text-muted">Opt in on each browser. Push messages contain a generic reminder to open your Notification Center; no private account or trading data is shown on the lock screen.</p><p className="text-xs text-muted">{config?config.count+" registered device(s)."+(!config.available?" Push delivery is not configured or available.":""):"Checking availability…"} {!browserSupported&&"This browser may not support Web Push."}</p><div className="flex flex-wrap gap-2"><button type="button" disabled={busy||!browserSupported||!config?.available} onClick={()=>change("register")} className="btn-gold px-3 py-2">Enable on this browser</button><button type="button" disabled={busy||!browserSupported} onClick={()=>change("remove")} className="btn-outline px-3 py-2">Disable this browser</button><button type="button" disabled={busy||!config?.count} onClick={()=>change("all")} className="btn-outline px-3 py-2">Disable all devices</button></div>{message&&<p role="status" className="text-sm">{message}</p>}</div>;
}
