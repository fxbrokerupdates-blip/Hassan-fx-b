/* TradingView's official advanced-chart embed. Fixed allowlist: URL parameters never become HTML. */
(() => {
 const params=new URLSearchParams(location.search);
 const symbols=["FX:EURUSD","FX:GBPUSD","FX:USDJPY","OANDA:XAUUSD","OANDA:XAGUSD","COINBASE:BTCUSD","COINBASE:ETHUSD","TVC:USOIL","OANDA:SPX500USD","OANDA:NAS100USD"];
 const intervals=["15","60","240","D","W"];
 const symbol=params.get("symbol")||"FX:EURUSD",interval=params.get("interval")||"D";
 const status=document.getElementById("chart-state");
 if(!symbols.includes(symbol)||!intervals.includes(interval)){status.textContent="Unsupported chart selection. Choose an available instrument and timeframe.";return;}
 const holder=document.querySelector(".tradingview-widget-container");
 const link=document.querySelector(".tradingview-widget-copyright a");
 link.href="https://www.tradingview.com/symbols/"+(symbol==="FX:EURUSD"?"EURUSD":symbol.replace(":","-"))+"/";
 link.textContent=(symbol==="FX:EURUSD"?"EUR/USD":symbol.split(":")[1])+" chart";
 const script=document.createElement("script");
 script.type="text/javascript";
 script.src="https://s3.tradingview.com/external-embedding/embed-widget-advanced-chart.js";
 script.async=true;
 script.textContent=JSON.stringify({allow_symbol_change:true,calendar:false,details:false,hide_side_toolbar:false,hide_top_toolbar:false,hide_legend:false,hide_volume:false,hotlist:false,interval,locale:"en",save_image:false,style:"1",symbol,theme:"dark",timezone:"Etc/UTC",withdateranges:true,compareSymbols:[],studies:[],autosize:true});
 script.onerror=()=>{status.textContent="TradingView could not be loaded. Use the provider link or retry.";};
 const timeout=setTimeout(()=>{status.textContent="Chart connection is taking longer than expected. Data availability depends on TradingView.";},20000);
 const sendFrame=()=>{const frame=holder.querySelector("iframe");if(frame&&window.parent!==window){try{const u=new URL(frame.src);if(u.origin==="https://www.tradingview-widget.com"&&u.pathname==="/embed-widget/advanced-chart/")window.parent.postMessage({type:"fxbu:tradingview-frame",url:u.href},location.origin);}catch{/* invalid provider URL: keep unavailable state */}}};
 window.addEventListener("message",e=>{if(e.source===window.parent&&e.origin===location.origin&&e.data?.type==="fxbu:request-tradingview-frame")sendFrame();});
 const observer=new MutationObserver(()=>{if(holder.querySelector("iframe")){sendFrame();clearTimeout(timeout);observer.disconnect();status.textContent="Provider frame opened. Chart data availability is determined by TradingView.";status.style.position="absolute";status.style.width="1px";status.style.height="1px";status.style.overflow="hidden";}});
 observer.observe(holder,{childList:true,subtree:true});
 holder.appendChild(script);
})();
