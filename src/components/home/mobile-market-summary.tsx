import Link from "next/link";
import {ArrowRight,Building2,TrendingUp} from "lucide-react";
import {homeMarketData} from "@/lib/data/home-market";
import {observationLabel} from "@/lib/data/market-metrics";
export async function MobileMarketSummary(){
 const {rates,current,brokers,checked}=await homeMarketData();
 const selected=[...brokers].sort((a,b)=>Number(checked.has(b.id))-Number(checked.has(a.id))||a.name.localeCompare(b.name)).slice(0,3);
 return <div className="container-site mt-4 space-y-3">
 <section aria-label="Mobile market summary" className="fx-mobile-summary">
 <div className="fx-mobile-summary-title"><TrendingUp size={19} aria-hidden="true"/><h2>Market snapshot</h2><Link href="/market-quotes">All markets <ArrowRight size={14}/></Link></div>
 <p className="text-xs text-muted">ECB reference rates · {current?.period??"Unavailable"} · {observationLabel(current?.period,3)}</p>
 <div className="fx-mobile-rate-grid">{rates.slice(0,4).map(r=><Link href="/market-quotes" key={r.symbol}><b>{r.symbol}</b><strong>{r.value===null?"—":r.value.toFixed(r.digits)}</strong><small className={r.change===null?"text-muted":r.change>=0?"text-emerald-300":"text-red-300"}>{r.change===null?"No change data":(r.change>=0?"+":"")+r.change.toFixed(2)+"%"}</small></Link>)}</div>
 </section>
 <section aria-label="Mobile broker research" className="fx-mobile-summary"><div className="fx-mobile-summary-title"><Building2 size={19} aria-hidden="true"/><h2>Broker research</h2><Link href="/brokers">Directory <ArrowRight size={14}/></Link></div><p className="text-xs text-muted">Research listings, not rankings or endorsements.</p>
 {selected.map(b=><Link key={b.id} href={"/brokers/"+b.slug} className="fx-mobile-broker-row"><span className="fx-mobile-tool-icon">{b.name.slice(0,2).toUpperCase()}</span><span><strong>{b.name}</strong><small>{checked.has(b.id)?"Recorded licence evidence":"Current licence not confirmed"}</small></span><ArrowRight size={16} aria-hidden="true"/></Link>)}
 {!selected.length&&<p className="text-sm text-muted py-3">No published broker profiles available.</p>}<Link href="/compare-brokers" className="btn-outline min-h-11 px-3 w-full mt-2">Compare brokers</Link></section>
 </div>;
}
