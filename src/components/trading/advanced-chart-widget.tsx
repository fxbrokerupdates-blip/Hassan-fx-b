"use client";
import {useState} from "react";

export function AdvancedChartWidget(){
 const [enabled,setEnabled]=useState(false);
 return <section aria-label="TradingView advanced chart" className="card-plain overflow-hidden p-4 space-y-3">
 <div className="flex items-center justify-between gap-3 flex-wrap"><h2 className="font-semibold">Interactive TradingView chart</h2>{enabled&&<button type="button" className="btn-outline px-3 py-2" onClick={()=>setEnabled(false)}>Hide interactive chart</button>}</div>
 {!enabled?<div className="rounded-xl border border-white/10 p-5 space-y-3"><p className="text-sm text-muted">Load the third-party chart for symbol changes, timeframes and chart tools. Your browser connects to TradingView and its data services only after you choose to load it.</p><button type="button" className="btn-gold px-4 py-2" onClick={()=>setEnabled(true)}>Load interactive chart</button></div>:<iframe src="/widgets/advanced-chart.html" title="Interactive chart by TradingView" sandbox="allow-scripts allow-popups allow-popups-to-escape-sandbox" className="w-full rounded-lg border-0" style={{height:"clamp(360px,65vh,600px)"}} loading="lazy"/>}
 <p className="text-xs text-muted">Chart data is provided by TradingView and may be delayed or unavailable. If the chart does not load, hide it and try again or open the provider directly. Display only; this site does not extract quotes or use this widget to trigger alerts. <a href="https://www.tradingview.com/symbols/EURUSD/" target="_blank" rel="noopener noreferrer" className="text-gold-400">Open chart on TradingView</a>.</p>
 </section>;
}
