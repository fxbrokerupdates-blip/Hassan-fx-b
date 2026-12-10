// Client-side shared clock: server epoch estimated at request midpoint.
let anchor:{serverMs:number;monoMs:number}|null=null;
export function clockAnchor(serverMs:number,startMono:number,endMono:number){
 const roundTrip=endMono-startMono;
 if(!Number.isSafeInteger(serverMs)||serverMs<0||!Number.isFinite(roundTrip)||roundTrip<0||roundTrip>2000)return null;
 return {serverMs:serverMs+roundTrip/2,monoMs:endMono};
}
export function calendarNow(){
 if(anchor&&typeof performance!=="undefined")return anchor.serverMs+(performance.now()-anchor.monoMs);
 return Date.now();
}
export async function synchronizeCalendarClock(signal?:AbortSignal){
 const start=performance.now();
 const response=await fetch("/api/calendar/clock",{cache:"no-store",signal});
 if(!response.ok)return false;
 const data:unknown=await response.json(),end=performance.now();
 const serverMs=data&&typeof data==="object"&&"serverMs" in data?data.serverMs:null;
 if(typeof serverMs!=="number")return false;
 const next=clockAnchor(serverMs,start,end);if(!next)return false;
 anchor=next;return true;
}
