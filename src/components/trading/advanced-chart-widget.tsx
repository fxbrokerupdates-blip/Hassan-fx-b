"use client";
import {useEffect,useRef,useState} from "react";
import {tradingViewFrameUrl} from "@/lib/data/tradingview-frame";
const instruments=[["FX:EURUSD","EUR/USD"],["FX:GBPUSD","GBP/USD"],["FX:USDJPY","USD/JPY"],["OANDA:XAUUSD","Gold"],["OANDA:XAGUSD","Silver"],["COINBASE:BTCUSD","Bitcoin"],["COINBASE:ETHUSD","Ethereum"],["TVC:USOIL","Crude oil"],["OANDA:SPX500USD","S&P 500 CFD"],["OANDA:NAS100USD","Nasdaq 100 CFD"]];
const periods=[["15","15 minutes"],["60","1 hour"],["240","4 hours"],["D","1 day"],["W","1 week"]];
function ProviderFrame({src}:{src:string}){
 const bootstrap=useRef<HTMLIFrameElement>(null);
 const [provider,setProvider]=useState<string|null>(null);
 useEffect(()=>{
  function receive(event:MessageEvent){
   if(event.origin!=="null"||!bootstrap.current||event.source!==bootstrap.current.contentWindow||event.data?.type!=="fxbu:tradingview-frame")return;
   const url=tradingViewFrameUrl(event.data.url);
   if(url)setProvider(url);
  }
  window.addEventListener("message",receive);
  return ()=>window.removeEventListener("message",receive);
 },[]);
 // The third-party loader never executes in the application origin.
 // Only the validated cross-origin widget receives its own origin.
 // Distinct keys prevent React reusing the opaque loader browsing context during navigation.
 return provider?<iframe key="provider-frame" sandbox="allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox" src={provider} title="Interactive chart by TradingView" referrerPolicy="origin" className="w-full rounded-lg border-0" style={{height:"clamp(360px,65vh,600px)"}}/>:<iframe key="opaque-bootstrap" ref={bootstrap} src={src} onLoad={()=>bootstrap.current?.contentWindow?.postMessage({type:"fxbu:request-tradingview-frame"},"*")} title="Interactive chart by TradingView" sandbox="allow-scripts allow-popups allow-popups-to-escape-sandbox" className="w-full rounded-lg border-0" style={{height:"clamp(360px,65vh,600px)"}} loading="lazy"/>;
}
export function AdvancedChartWidget(){
 const [enabled,setEnabled]=useState(false),[symbol,setSymbol]=useState(instruments[0][0]),[period,setPeriod]=useState("D"),[retry,setRetry]=useState(0);
 const src=symbol===instruments[0][0]&&period==="D"?"/widgets/advanced-chart.html":"/widgets/advanced-chart.html?"+new URLSearchParams({symbol,interval:period}).toString();
 return <section id="interactive-chart" aria-label="TradingView advanced chart" className="card-plain overflow-hidden p-4 space-y-3">
 <div className="flex items-center justify-between gap-3 flex-wrap"><h2 className="font-semibold">Interactive TradingView chart</h2>{enabled&&<button type="button" className="btn-outline px-3 py-2" onClick={()=>setEnabled(false)}>Hide interactive chart</button>}</div>
 <div className="grid gap-2 sm:grid-cols-2"><label className="text-sm">Chart instrument<select className="input mt-1" value={symbol} onChange={e=>setSymbol(e.target.value)}>{instruments.map(([v,t])=><option key={v} value={v}>{t}</option>)}</select></label><label className="text-sm">Chart timeframe<select className="input mt-1" value={period} onChange={e=>setPeriod(e.target.value)}>{periods.map(([v,t])=><option key={v} value={v}>{t}</option>)}</select></label></div>
 {!enabled?<div className="rounded-xl border border-white/10 p-5 space-y-3"><p className="text-sm text-muted">Load the third-party chart for symbol changes, timeframes and chart tools. Your browser connects to TradingView and its data services only after you choose to load it.</p><button type="button" className="btn-gold px-4 py-2" onClick={()=>setEnabled(true)}>Load interactive chart</button></div>:<><ProviderFrame key={src+retry} src={src}/><button type="button" className="btn-outline px-3 py-2" onClick={()=>setRetry(x=>x+1)}>Reload chart</button></>}
 <p className="text-xs text-muted">Chart data is provided by TradingView and may be delayed or unavailable. Use the chart&apos;s built-in search for other available instruments. If the chart does not load, hide it and try again or open the provider directly. Display only; this site does not extract quotes or use this widget to trigger alerts. <a href={"https://www.tradingview.com/symbols/"+(symbol==="FX:EURUSD"?"EURUSD":symbol.replace(":","-"))+"/"} target="_blank" rel="noopener noreferrer" className="text-gold-400">Open chart on TradingView</a>.</p>
 </section>;
}
