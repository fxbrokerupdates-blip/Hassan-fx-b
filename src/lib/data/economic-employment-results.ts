import type {EconomicEvent} from "./economic-events";
const months=["January","February","March","April","May","June","July","August","September","October","November","December"];
export function employmentReleaseIdentity(e:EconomicEvent){
 if(e.provider!=="BLS"||e.currency!=="USD"||!e.utc)return null;
 const match=e.name.match(/^Employment situation — ([A-Za-z]+) \(NFP\)$/);
 if(!match)return null;
 const m=months.indexOf(match[1])+1;
 if(!m||!/^\d{4}-\d{2}-\d{2}$/.test(e.date))return null;
 const releaseMonth=Number(e.date.slice(5,7)),year=Number(e.date.slice(0,4))-(m>releaseMonth?1:0);
 return {date:e.date,reference:year+"-"+String(m).padStart(2,"0")};
}
export type EmploymentReleaseRow={release_date:string;reference_period:string;scheduled_utc:string;observed_at:string;payrolls:number;previous_payrolls:number|null;revised_previous:number|null;unemployment:number|null;source_url:string};
const signed=(n:number)=>(n>0?"+":"")+n.toLocaleString("en-US");
export function mergeEmploymentResults(events:EconomicEvent[],results:EmploymentReleaseRow[],now:Date){
 const rows=events.map(e=>({...e})); 
 for(const row of results){
  const expected="https://www.bls.gov/news.release/archives/empsit_"+row.release_date.slice(5,7)+row.release_date.slice(8,10)+row.release_date.slice(0,4)+".htm";
  const scheduled=Date.parse(row.scheduled_utc),observed=Date.parse(row.observed_at);
  if(row.source_url!==expected||!Number.isFinite(scheduled)||!Number.isFinite(observed)||scheduled>observed||observed>now.getTime()||!Number.isSafeInteger(row.payrolls))continue;
  const matches=rows.filter(e=>{const id=employmentReleaseIdentity(e);return id?.date===row.release_date&&id.reference+"-01"===row.reference_period&&Date.parse(e.utc!)===scheduled&&!e.cancelled&&!e.scheduleUnconfirmed;});
  if(matches.length!==1)continue;
  const event=matches[0],source=row.source_url;
  if(!event.actual||event.actualSecondary){event.actual={value:signed(row.payrolls),source};event.actualSecondary=false;}
  if(!event.previous&&Number.isSafeInteger(row.previous_payrolls))event.previous={value:signed(row.previous_payrolls!),source};
  if(!event.revisedPrevious&&Number.isSafeInteger(row.revised_previous))event.revisedPrevious={value:signed(row.revised_previous!),source};
  const name="Unemployment rate — "+months[Number(row.reference_period.slice(5,7))-1];
  if(row.unemployment!==null&&Number.isFinite(row.unemployment)&&row.unemployment>=0&&row.unemployment<=100){
   const existing=rows.find(e=>e.provider==="BLS"&&e.currency==="USD"&&e.date===event.date&&e.name===name&&e.utc&&Date.parse(e.utc)===scheduled);
   const actual={value:row.unemployment.toFixed(1)+"%",source};
   if(existing&&!existing.cancelled&&(!existing.actual||existing.actualSecondary)){existing.actual=actual;existing.actualSecondary=false;}
   else if(!existing)rows.push({date:event.date,utc:event.utc,currency:"USD",name,provider:"BLS",url:source,impact:"High",actual});
  }
 }
 return rows;
}

/** Only a recently collected official schedule can authorize a future automatic fetch.
 * A stale curated date must not trigger an embargo-sensitive result request. */
export function dueEmploymentRelease(events:(EconomicEvent&{reference:string})[],lastSuccess:string|null,now:Date){
 const age=now.getTime()-Date.parse(lastSuccess??"");
 if(!Number.isFinite(age)||age<0||age>24*3600000)return null;
 const candidates=events.flatMap(e=>{
  const identity=employmentReleaseIdentity(e);
  if(!identity||identity.reference!==e.reference||!e.utc||e.cancelled||e.scheduleUnconfirmed)return [];
  const t=Date.parse(e.utc);
  return Number.isFinite(t)&&t<=now.getTime()&&t>=now.getTime()-24*3600000?[{...identity,utc:e.utc}]:[];
 }).sort((a,b)=>Date.parse(b.utc)-Date.parse(a.utc));
 if(!candidates.length||candidates.filter(c=>c.reference===candidates[0].reference).length!==1)return null;
 return candidates[0];
}
