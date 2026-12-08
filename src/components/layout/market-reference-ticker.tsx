import Link from "next/link";
import {homeReferenceRates} from "@/lib/data/home-market";
import {observationLabel} from "@/lib/data/market-metrics";
export async function MarketReferenceTicker(){
 const {current,rates}=await homeReferenceRates();
 return <section className="fx-master-ticker" aria-label="Market reference ticker"><span className="fx-master-ticker-source">ECB daily reference · {current?.period??"Unavailable"} · {observationLabel(current?.period,3)}</span>{["EUR/USD","GBP/USD","USD/JPY","AUD/USD","XAU/USD","BTC/USD"].map(symbol=>{const r=rates.find(x=>x.symbol===symbol);return <Link key={symbol} href={symbol==="XAU/USD"?"/market-quotes?asset=gold":symbol==="BTC/USD"?"/market-quotes?asset=crypto":"/market-quotes"}><b>{symbol}</b><span>{r?.value==null?"Unavailable":r.value.toFixed(r.digits)}</span>{r?.change!=null&&<strong className={r.change>=0?"fx-master-positive":"fx-master-negative"}>{r.change>=0?"+":""}{r.change.toFixed(2)}%</strong>}</Link>})}<Link href="/market-quotes">More markets →</Link></section>;
}
