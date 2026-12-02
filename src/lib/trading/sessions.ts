export const sessions=[
 {name:"Sydney",zone:"Australia/Sydney",open:8,close:17},
 {name:"Tokyo",zone:"Asia/Tokyo",open:9,close:18},
 {name:"London",zone:"Europe/London",open:8,close:17},
 {name:"New York",zone:"America/New_York",open:8,close:17},
] as const;
type Session=(typeof sessions)[number];
const DAY=86400000;
// Only four fixed market zones. Reuse Intl formatters across one-second ticks.
const formatters=new Map<string,Intl.DateTimeFormat>(sessions.map(s=>[s.zone,new Intl.DateTimeFormat("en-CA",{timeZone:s.zone,year:"numeric",month:"2-digit",day:"2-digit",hour:"2-digit",minute:"2-digit",second:"2-digit",hourCycle:"h23"})]));
function parts(ms:number,zone:string){
 const formatter=formatters.get(zone);if(!formatter)throw Error("Unsupported market zone");
 const out=Object.fromEntries(formatter.formatToParts(ms).filter(p=>p.type!=="literal").map(p=>[p.type,Number(p.value)]));
 return {year:out.year,month:out.month,day:out.day,hour:out.hour,minute:out.minute,second:out.second};
}
function utcForLocal(y:number,m:number,d:number,h:number,zone:string){
 const target=Date.UTC(y,m-1,d,h);
 let ms=target;
 for(let i=0;i<3;i++){
  const p=parts(ms,zone);
  const observed=Date.UTC(p.year,p.month-1,p.day,p.hour,p.minute,p.second);
  ms+=target-observed;
 }
 return ms;
}
export function sessionStatus(now:number,session:Session){
 const p=parts(now,session.zone),today=Date.UTC(p.year,p.month-1,p.day);
 for(let i=0;i<=7;i++){
  const d=new Date(today+i*DAY);
  if(d.getUTCDay()===0||d.getUTCDay()===6)continue;
  const start=utcForLocal(d.getUTCFullYear(),d.getUTCMonth()+1,d.getUTCDate(),session.open,session.zone);
  const end=utcForLocal(d.getUTCFullYear(),d.getUTCMonth()+1,d.getUTCDate(),session.close,session.zone);
  if(now>=start&&now<end)return {open:true,nextChange:end};
  if(now<start)return {open:false,nextChange:start};
 }
 throw Error("No weekday found");
}
export function countdown(ms:number){
 const s=Math.max(0,Math.ceil(ms/1000)),h=Math.floor(s/3600),m=Math.floor(s/60)%60;
 return [h,m,s%60].map(n=>String(n).padStart(2,"0")).join(":");
}
