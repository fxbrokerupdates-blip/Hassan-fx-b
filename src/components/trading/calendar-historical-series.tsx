import "server-only";
import {createSupabasePublic} from "@/lib/supabase/server";
import {seriesUrl,type BlsSeries} from "@/lib/data/bls-public-series";
import {BOC_RATE_URL,EUROSTAT_HICP_URL} from "@/lib/data/international-economic-series";
import {ONS_CPI_URL} from "@/lib/data/ons-economic-series";
import {RBA_TARGET_URL} from "@/lib/data/rba-economic-series";
import {SNB_RATE_URL} from "@/lib/data/snb-economic-series";
import type {EconomicEvent} from "@/lib/data/economic-events";
const labels:Record<BlsSeries,string>={CPI:"Consumer price index",CORE_CPI:"Core consumer price index",PPI:"Final demand producer price index",PAYROLLS:"Nonfarm payroll employment (thousands)",UNEMPLOYMENT:"Unemployment rate (%)"};
const international={
 "SNB-LZ":{label:"SNB policy rate (%)",url:SNB_RATE_URL,publisher:"Swiss National Bank",daily:true},
 V39079:{label:"Bank of Canada overnight target (%)",url:BOC_RATE_URL,publisher:"Bank of Canada",daily:true},
 FIRMMCRTD:{label:"RBA cash rate target (%)",url:RBA_TARGET_URL,publisher:"Reserve Bank of Australia",daily:true},
 D7G7:{label:"UK CPI annual rate (%)",url:ONS_CPI_URL,publisher:"Office for National Statistics",daily:false},
 "EA21-HICP":{label:"Euro area HICP annual rate (%)",url:EUROSTAT_HICP_URL,publisher:"Eurostat",daily:false}
} as const;
function internationalKey(event:EconomicEvent):keyof typeof international|null{
 const name=event.name.toLowerCase();
 if(event.currency==="CHF"&&event.provider==="Swiss National Bank"&&name==="snb monetary policy assessment")return "SNB-LZ";
 if(event.currency==="CAD"&&event.provider==="Bank of Canada"&&name==="bank of canada interest rate announcement")return "V39079";
 if(event.currency==="AUD"&&event.provider==="Reserve Bank of Australia"&&name==="rba monetary policy decision")return "FIRMMCRTD";
 if(event.currency==="GBP"&&event.provider==="ONS"&&/^cpi.*(?:year on year|yoy|annual)/i.test(name)&&!/core|housing/i.test(name))return "D7G7";
 if(event.currency==="EUR"&&event.provider==="Eurostat"&&/^hicp.*(?:year on year|yoy|annual)/i.test(name)&&!/core|excluding/i.test(name))return "EA21-HICP";
 return null;
}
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
 const key=keyFor(event),ik=internationalKey(event);if(!key&&!ik)return null;
 const info=ik?international[ik]:{label:labels[key!],url:seriesUrl(key!),publisher:"U.S. Bureau of Labor Statistics",daily:false};
 const periodLabel=(date:string)=>info.daily?date:date.slice(0,7);
 const db=createSupabasePublic();
 const result=db?await (ik?db.from("international_series_latest").select("period,observed_value,observation_status,received_at").eq("series",ik):db.from("bls_series_latest").select("period,observed_value,preliminary,received_at").eq("series",key!)).order("period",{ascending:false}).limit(info.daily?60:36):null;
 const points=(result?.data??[]).flatMap(r=>{const date=String(r.period),value=Number(r.observed_value);return r.observed_value!==null&&Number.isFinite(value)&&/^\d{4}-\d{2}-\d{2}$/.test(date)&&Number.isFinite(Date.parse(date))&&(info.daily||date.endsWith("-01"))?[{date,value,preliminary:"preliminary" in r&&r.preliminary===true,status:"observation_status" in r&&typeof r.observation_status==="string"?r.observation_status:null}]:[];}).reverse();
 const min=Math.min(...points.map(p=>p.value)),max=Math.max(...points.map(p=>p.value));
 const first=points[0],last=points.at(-1);
 const x=(date:string)=>{const ms=Date.parse(date),start=Date.parse(first.date),end=Date.parse(last!.date);return 36+((ms-start)/(end-start||1))*560;};
 const y=(value:number)=>108-(max===min?0.5:(value-min)/(max-min))*88;
 return <section className="fx-v2-panel mt-3" aria-label="Historical economic observations"><h3 className="font-semibold">Historical economic observations</h3><p className="text-sm text-muted">{info.label} · Latest revisable observations, not original news-release results.</p>
 {!points.length?<p className="text-sm text-muted">No stored observations available.</p>:<><p className="text-sm">Latest: <strong>{last!.value.toLocaleString("en-US",{maximumFractionDigits:3})}</strong> · {periodLabel(last!.date)}{last!.preliminary?" · Preliminary":last!.status?" · Source status: "+last!.status:""}</p>
 {points.length>1&&<svg className="w-full" viewBox="0 0 620 145" role="img" aria-label={info.label+" historical observations chart"}><path d="M36 20H596 M36 108H596" stroke="currentColor" opacity=".15" fill="none"/><text x="36" y="14" fontSize="10" fill="currentColor">{max.toLocaleString("en-US")}</text><text x="36" y="121" fontSize="10" fill="currentColor">{min.toLocaleString("en-US")}</text>{points.map((p,i)=>{if(!i)return null;const previous=points[i-1];const gap=(Number(p.date.slice(0,4))-Number(previous.date.slice(0,4)))*12+Number(p.date.slice(5,7))-Number(previous.date.slice(5,7));return !info.daily&&gap===1?<line key={p.date} x1={x(previous.date)} y1={y(previous.value)} x2={x(p.date)} y2={y(p.value)} stroke="#c9a45d" strokeWidth="2"/>:null;})}{points.map(p=><circle key={p.date} cx={x(p.date)} cy={y(p.value)} r="2.5" fill="#c9a45d"><title>{periodLabel(p.date)}: {p.value}{p.preliminary?" (preliminary)":""}</title></circle>)}<text x="36" y="140" fontSize="10" fill="currentColor">{periodLabel(first.date)}</text><text x="596" y="140" textAnchor="end" fontSize="10" fill="currentColor">{periodLabel(last!.date)}</text></svg>}
 <details className="text-sm"><summary>View stored observations ({points.length})</summary><div className="overflow-x-auto"><table className="table-clean"><thead><tr><th>Period</th><th>Value</th><th>Status</th></tr></thead><tbody>{[...points].reverse().map(p=><tr key={p.date}><td>{periodLabel(p.date)}</td><td>{p.value.toLocaleString("en-US",{maximumFractionDigits:3})}</td><td>{p.preliminary?"Preliminary":p.status?"Source status: "+p.status:"Published observation"}</td></tr>)}</tbody></table></div></details></>}
 <p className="text-xs text-muted">Source: <a className="text-gold-400" href={info.url} target="_blank" rel="noopener noreferrer">{info.publisher}</a>. Missing observations are not interpolated.</p></section>;
}
