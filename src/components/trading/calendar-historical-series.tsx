import "server-only";
import {createSupabasePublic} from "@/lib/supabase/server";
import {seriesUrl,type BlsSeries} from "@/lib/data/bls-public-series";
import type {EconomicEvent} from "@/lib/data/economic-events";
const labels:Record<BlsSeries,string>={CPI:"Consumer price index",CORE_CPI:"Core consumer price index",PPI:"Final demand producer price index",PAYROLLS:"Nonfarm payroll employment (thousands)",UNEMPLOYMENT:"Unemployment rate (%)"};
function keyFor(event:EconomicEvent):BlsSeries|null{
 if(event.provider!=="BLS"||event.currency!=="USD")return null;
 const name=event.name.toLowerCase();
 if(name.startsWith("core cpi"))return "CORE_CPI";
 if(name.startsWith("cpi")||name.startsWith("consumer price index"))return "CPI";
 if(name.startsWith("ppi")||name.startsWith("producer price index"))return "PPI";
 if(name.includes("employment situation")||name.includes("(nfp)"))return "PAYROLLS";
 if(name.startsWith("unemployment rate"))return "UNEMPLOYMENT";
 return null;
}
export async function CalendarHistoricalSeries({event}:{event:EconomicEvent}){
 const key=keyFor(event);if(!key)return null;
 const db=createSupabasePublic();
 const result=db?await db.from("bls_series_latest").select("period,observed_value,preliminary,received_at").eq("series",key).order("period",{ascending:false}).limit(36):null;
 const points=(result?.data??[]).flatMap(r=>{const date=String(r.period),value=Number(r.observed_value);return r.observed_value!==null&&Number.isFinite(value)&&/^\d{4}-\d{2}-01$/.test(date)?[{date,value,preliminary:r.preliminary===true}]:[];}).reverse();
 const min=Math.min(...points.map(p=>p.value)),max=Math.max(...points.map(p=>p.value));
 const first=points[0],last=points.at(-1);
 const x=(date:string)=>{const ms=Date.parse(date),start=Date.parse(first.date),end=Date.parse(last!.date);return 36+((ms-start)/(end-start||1))*560;};
 const y=(value:number)=>108-(max===min?0.5:(value-min)/(max-min))*88;
 return <section className="fx-v2-panel mt-3" aria-label="Historical economic observations"><h3 className="font-semibold">Historical economic observations</h3><p className="text-sm text-muted">{labels[key]} · Latest revisable observations, not original news-release results.</p>
 {!points.length?<p className="text-sm text-muted">No stored observations available.</p>:<><p className="text-sm">Latest: <strong>{last!.value.toLocaleString("en-US",{maximumFractionDigits:3})}</strong> · {last!.date.slice(0,7)}{last!.preliminary?" · Preliminary":""}</p>
 {points.length>1&&<svg className="w-full" viewBox="0 0 620 145" role="img" aria-label={labels[key]+" historical observations chart"}><path d="M36 20H596 M36 108H596" stroke="currentColor" opacity=".15" fill="none"/><text x="36" y="14" fontSize="10" fill="currentColor">{max.toLocaleString("en-US")}</text><text x="36" y="121" fontSize="10" fill="currentColor">{min.toLocaleString("en-US")}</text>{points.map((p,i)=>{if(!i)return null;const previous=points[i-1];const gap=(Number(p.date.slice(0,4))-Number(previous.date.slice(0,4)))*12+Number(p.date.slice(5,7))-Number(previous.date.slice(5,7));return gap===1?<line key={p.date} x1={x(previous.date)} y1={y(previous.value)} x2={x(p.date)} y2={y(p.value)} stroke="#c9a45d" strokeWidth="2"/>:null;})}{points.map(p=><circle key={p.date} cx={x(p.date)} cy={y(p.value)} r="2.5" fill="#c9a45d"><title>{p.date.slice(0,7)}: {p.value}{p.preliminary?" (preliminary)":""}</title></circle>)}<text x="36" y="140" fontSize="10" fill="currentColor">{first.date.slice(0,7)}</text><text x="596" y="140" textAnchor="end" fontSize="10" fill="currentColor">{last!.date.slice(0,7)}</text></svg>}
 <details className="text-sm"><summary>View stored observations ({points.length})</summary><div className="overflow-x-auto"><table className="table-clean"><thead><tr><th>Period</th><th>Value</th><th>Status</th></tr></thead><tbody>{[...points].reverse().map(p=><tr key={p.date}><td>{p.date.slice(0,7)}</td><td>{p.value.toLocaleString("en-US",{maximumFractionDigits:3})}</td><td>{p.preliminary?"Preliminary":"Published observation"}</td></tr>)}</tbody></table></div></details></>}
 <p className="text-xs text-muted">Source: <a className="text-gold-400" href={seriesUrl(key)} target="_blank" rel="noopener noreferrer">U.S. Bureau of Labor Statistics</a>. Missing months are not interpolated.</p></section>;
}
