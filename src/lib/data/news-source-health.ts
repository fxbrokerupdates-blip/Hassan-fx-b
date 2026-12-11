export type SourceHealthStatus="Healthy"|"Delayed"|"Stale"|"Unavailable"|"Disabled"|"Configuration required"|"Under review";
export type NewsSourceHealthInput={enabled:boolean;collection_permitted:boolean;consecutive_failures:number;last_error:string|null;last_success_at:string|null;next_run_at:string|null;refresh_minutes:number};
export function newsSourceHealth(source:NewsSourceHealthInput,now=Date.now()):SourceHealthStatus {
 if(!source.collection_permitted)return "Configuration required";
 if(!source.enabled)return source.consecutive_failures>=3&&/HTTP (?:fetch failed: )?(?:401|403)\b/i.test(source.last_error??"")?"Unavailable":"Disabled";
 if(source.consecutive_failures>0)return "Unavailable";
 if(!source.last_success_at||!Number.isFinite(source.refresh_minutes)||source.refresh_minutes<=0||!Number.isInteger(source.refresh_minutes)||!Number.isFinite(source.consecutive_failures)||source.consecutive_failures<0)return "Under review";
 const age=now-Date.parse(source.last_success_at);
 const refresh=Math.max(1,source.refresh_minutes)*60_000;
 if(!Number.isFinite(age)||age<0)return "Under review";
 if(age>refresh*3)return "Stale";
 const next=source.next_run_at?Date.parse(source.next_run_at):NaN;
 if(!Number.isFinite(next))return "Under review";
 if(age>refresh*1.5||(Number.isFinite(next)&&now>next+refresh))return "Delayed";
 return "Healthy";
}

export function newsCollectorHealth(sources:NewsSourceHealthInput[],queryFailed=false,now=Date.now()):"Healthy"|"Degraded"|"Failed"|"Not Configured" {
 if(queryFailed)return "Failed";
 const relevant=sources.filter(s=>s.enabled||newsSourceHealth(s,now)==="Unavailable");
 if(!relevant.length)return "Not Configured";
 const states=relevant.map(s=>newsSourceHealth(s,now));
 if(states.every(s=>s==="Unavailable"))return "Failed";
 return states.every(s=>s==="Healthy")?"Healthy":"Degraded";
}
// Never forward arbitrary provider/database messages to the browser.
export function safeSourceError(value:string|null):string {
 if(!value)return "—";
 const match=/^HTTP (?:fetch failed: )?([1-5][0-9]{2})(?:\b|$)/i.exec(value);
 return match?"HTTP "+match[1]:"Collection failed — details withheld";
}
export function validHealthDate(value:string|null):boolean {
 return !!value&&Number.isFinite(Date.parse(value));
}
