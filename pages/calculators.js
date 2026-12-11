
(()=>{'use strict';
const inputs={balance:['Balance',1000,.01],risk:['Risk %',1,0,100],stop:['Stop distance (pips)',30,.000001],target:['Target distance (pips)',60,.000001],lots:['Lots',.1,0],contract:['Contract units per lot',100000,.000001],pip:['Pip size (price units)',.0001,.000000001],fx:['Account currency per quote unit',1,.000000001],price:['Price',1.1,.000000001],leverage:['Leverage (1:X)',100,1],entry:['Entry price',1.1,0],exit:['Exit price',1.105,0],side:['Direction: 1 buy / -1 sell',1,-1,1],fees:['Total fees',0,0],rate:['Rate',5,-1000000],periods:['Periods',12,0,1200],volume:['Eligible volume (lots)',10,0],nights:['Weighted nights',3,0],spread:['Spread (pips)',1.2,0],peak:['Peak equity',1500,.01],current:['Current equity',1200,0],start:['Swing start',1.1,0],end:['Swing end',1.12,0],high:['Previous high',1.12,0],low:['Previous low',1.1,0],close:['Previous close',1.11,0],amount:['Amount',1000,0],notional:['Absolute notional',10000,0],equity:['Equity',1000,.01],commission:['Round-trip commission per lot',7,0],other:['Other costs',0,0],loss:['Equity lost (%)',20,0,99.9999],percent:['Close percentage',50,0,100],r1:['Position 1 risk',10,0],r2:['Position 2 risk',15,0],r3:['Other positions risk',0,0]};
const p=v=>v.contract*v.pip*v.fx;
const d=v=>{if(Math.abs(v.side)!==1)throw Error('Direction must be 1 or -1');return v.side;};
const spec='Use actual broker contract size, pip size and manual quote-to-account conversion. Fees, slippage and broker volume steps may affect results.';
const M=(n,v)=>[n,v];
const list=[
['pip','Pip Value','lots contract pip fx','Lots × contract × pip size × conversion',v=>[M('Value per pip',v.lots*p(v))]],
['position-size','Position / Lot Size','balance risk stop contract pip fx','Balance × risk% ÷ stop pips ÷ pip value per lot',v=>[M('Theoretical lots',v.balance*v.risk/100/v.stop/p(v)),M('Risk budget',v.balance*v.risk/100)]],
['margin','Margin','lots contract price fx leverage','Lots × contract × price × conversion ÷ leverage',v=>[M('Estimated margin',v.lots*v.contract*v.price*v.fx/v.leverage)]],
['profit','Profit / Loss','entry exit side lots contract fx fees','Direction × price change × lots × contract × conversion − fees',v=>[M('Net P/L',d(v)*(v.exit-v.entry)*v.lots*v.contract*v.fx-v.fees)]],
['risk-reward','Risk / Reward','stop target','Target ÷ stop; stop ÷ (stop + target) × 100',v=>[M('Reward per 1 risk',v.target/v.stop),M('Break-even win rate (%)',100*v.stop/(v.stop+v.target))]],
['compounding','Compounding','balance rate periods','Balance × (1 + rate/100)^periods',v=>{if(v.rate< -100||!Number.isInteger(v.periods))throw Error('Rate must be at least -100%; periods must be whole.');return [M('Hypothetical ending balance',v.balance*(1+v.rate/100)**v.periods)]}],
['ib-commission','IB Commission','volume rate','Eligible lots × commission per lot',v=>[M('Commission',v.volume*v.rate)]],
['cashback','Cashback / Rebate','volume rate','Eligible lots × rebate per lot',v=>[M('Rebate',v.volume*v.rate)]],
['swap','Swap','lots rate nights','Lots × signed swap per lot per night × weighted nights',v=>[M('Signed swap',v.lots*v.rate*v.nights)]],
['spread','Spread Cost','lots contract pip fx spread','Spread pips × lots × pip value per lot',v=>[M('Spread cost',v.spread*v.lots*p(v))]],
['drawdown','Drawdown','peak current','max(0, peak − current) ÷ peak × 100',v=>[M('Drawdown (%)',100*Math.max(0,v.peak-v.current)/v.peak)]],
['fibonacci','Fibonacci Retracement','start end','End − (end − start) × ratio',v=>[.236,.382,.5,.618,.786].map(r=>M((r*100).toFixed(1)+'%',v.end-(v.end-v.start)*r))],
['pivot','Classic Pivot Points','high low close','P = (H + L + C)/3; R1 = 2P − L; S1 = 2P − H; R2/S2 = P ± range',v=>{if(v.low>v.high||v.close<v.low||v.close>v.high)throw Error('Invalid price range');let x=(v.high+v.low+v.close)/3;return [M('Pivot',x),M('R1',2*x-v.low),M('S1',2*x-v.high),M('R2',x+v.high-v.low),M('S2',x-v.high+v.low)]}],
['currency-converter','Manual Currency Converter','amount rate','Amount × manually entered exchange rate',v=>{if(v.rate<=0)throw Error('Rate must be positive');return [M('Converted amount',v.amount*v.rate)]}],
['leverage','Effective Leverage','notional equity','Absolute notional ÷ equity',v=>[M('Effective leverage (×)',v.notional/v.equity)]],
['trading-cost','Trading Cost','lots contract pip fx spread commission other','Spread cost + commission × lots + other',v=>[M('Estimated cost',v.spread*v.lots*p(v)+v.commission*v.lots+v.other)]],
['break-even','Break-Even Price','entry side lots contract fx fees','Entry + direction × total costs ÷ (lots × contract × conversion)',v=>[M('Break-even price',v.entry+d(v)*v.fees/(v.lots*v.contract*v.fx))]],
['recovery','Equity Recovery','loss','Loss% ÷ (100 − loss%) × 100',v=>[M('Required gain (%)',100*v.loss/(100-v.loss))]],
['partial-close','Partial Close','lots percent entry exit side contract fx','Closed lots = lots × percentage; gross P/L = direction × price change × closed lots × contract × conversion',v=>{let l=v.lots*v.percent/100;return [M('Closed lots',l),M('Remaining lots',v.lots-l),M('Gross P/L',d(v)*(v.exit-v.entry)*l*v.contract*v.fx)]}],
['portfolio-risk','Portfolio Risk','balance r1 r2 r3','Sum of stop risks ÷ balance × 100',v=>[M('Aggregate risk (%)',100*(v.r1+v.r2+v.r3)/v.balance)]],
['position-management','Position Management','entry side lots contract pip fx stop target','Entry ± direction × pip distance × pip size',v=>[M('Stop price',v.entry-d(v)*v.stop*v.pip),M('Target price',v.entry+d(v)*v.target*v.pip),M('Stop risk',v.stop*v.lots*p(v))]]
];
function calculate(slug,raw){let t=list.find(x=>x[0]===slug);if(!t)throw Error('Unknown tool');let v={};for(let k of t[2].split(' ')){let [l,i,min,max=1e12]=inputs[k],n=Number(raw[k]);if(raw[k]==null||String(raw[k]).trim()===''||!Number.isFinite(n)||n<min||n>max)throw Error('Invalid '+l);v[k]=n;}if(['ib-commission','cashback'].includes(slug)&&v.rate<0)throw Error('Rate must be non-negative');if(slug==='break-even'&&v.lots<=0)throw Error('Lots must be positive');const res=t[4](v);if(res.some(x=>!Number.isFinite(x[1])))throw Error('Result exceeds numeric range; check inputs.');return res;}
function show(t){const rateLabels={'compounding':'Return per period (%)','ib-commission':'Commission per lot','cashback':'Rebate per lot','swap':'Signed swap per lot per night','currency-converter':'Target currency per source unit'};page(t[1]+' Calculator',a('/trading-tools','← All calculators','calc-back')+'<div class="calc-layout"><form id="calc-form">'+t[2].split(' ').map(k=>{let [l,i,min,max=1e12]=inputs[k];return '<label>'+esc(k==='rate'?rateLabels[t[0]]||l:l)+'<input required name="'+k+'" type="number" step="any" min="'+min+'" max="'+max+'" value="'+i+'"></label>'}).join('')+'<button class="btn gold">Calculate</button></form><section class="calc-result"><h2>Results</h2><div id="calc-output" role="status"></div><h3>Formula</h3><p>'+esc(t[3])+'</p><p>'+esc(spec)+' All monetary results use account currency unless noted. Hypothetical estimates, not live quotes or financial advice.</p></section></div>');const form=document.getElementById('calc-form'),out=document.getElementById('calc-output');const update=()=>{try{out.innerHTML=calculate(t[0],Object.fromEntries(new FormData(form))).map(([l,v])=>'<div class="calc-value">'+esc(l)+'<strong>'+esc(new Intl.NumberFormat('en-US',{maximumSignificantDigits:10}).format(v))+'</strong></div>').join('')}catch(e){out.textContent=e.message}};form.addEventListener('submit',e=>{e.preventDefault();update()});update();}
const sessionDefinitions=[['Sydney','Australia/Sydney',8,17],['Tokyo','Asia/Tokyo',9,18],['London','Europe/London',8,17],['New York','America/New_York',8,17]];
const sessionFormatters=new Map();
function sessionParts(ms,zone){if(!sessionFormatters.has(zone))sessionFormatters.set(zone,new Intl.DateTimeFormat('en-US',{timeZone:zone,weekday:'short',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}));return Object.fromEntries(sessionFormatters.get(zone).formatToParts(new Date(ms)).filter(x=>x.type!=='literal').map(x=>[x.type,x.value]));}
function sessionOpen(ms,def){const p=sessionParts(ms,def[1]);return !['Sat','Sun'].includes(p.weekday)&&+p.hour>=def[2]&&+p.hour<def[3];}
function sessionSnapshot(now=Date.now()){
 if(!Number.isFinite(now))throw Error('Invalid observation time');
 const base=Math.floor(now/60000)*60000;
 return sessionDefinitions.map(def=>{const [name,zone,start,end]=def,open=sessionOpen(base,def);let lo=base,hi=base+900000;
 for(;hi<=base+4*86400000&&sessionOpen(hi,def)===open;hi+=900000)lo=hi;
 if(hi>base+4*86400000)throw Error('Session transition unavailable');
 while(hi-lo>60000){const mid=lo+Math.floor((hi-lo)/120000)*60000;if(sessionOpen(mid,def)===open)lo=mid;else hi=mid;}
 return {name,zone,start,end,open,next:hi,local:sessionParts(now,zone)};});
}
function sessions(){page('Trading Sessions','<p>Indicative weekday local business hours; daylight-saving adjusted. Not a broker or exchange schedule; holidays are not included.</p><label>Display timezone <select id="session-zone"><option value="local">Device timezone</option><option value="UTC">UTC</option><option value="Asia/Kuala_Lumpur">Malaysia</option><option value="Asia/Karachi">Pakistan</option><option value="Asia/Kolkata">India</option><option value="Europe/London">London</option><option value="America/New_York">New York</option></select></label><p id="session-overlaps"></p><div id="session-cards" class="calc-grid"></div>');
 const el=document.getElementById('session-cards'),zone=document.getElementById('session-zone'),overlaps=document.getElementById('session-overlaps');
 const preferenceKey='fx-session-display-zone';
 try{const saved=localStorage.getItem(preferenceKey);if([...zone.options].some(o=>o.value===saved))zone.value=saved;}catch{}
 let snapshot=[],minute=-1,lastDisplayZone='';
 function tick(){const now=Date.now(),m=Math.floor(now/60000);
 const displayZone=zone.value==='local'?Intl.DateTimeFormat().resolvedOptions().timeZone:zone.value;
 if(m!==minute||displayZone!==lastDisplayZone){
   if(m!==minute){snapshot=sessionSnapshot(now);minute=m;}
   lastDisplayZone=displayZone;
   const fmt=new Intl.DateTimeFormat('en-GB',{timeZone:displayZone,weekday:'short',day:'2-digit',month:'short',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
   const active=snapshot.filter(s=>s.open).map(s=>s.name);
   const status=active.length>1?'Active overlap: '+active.join(' / '):active.length?'Active session: '+active[0]:'No indicative session currently open';
   if(overlaps.textContent!==status)overlaps.textContent=status;
   el.innerHTML=snapshot.map(s=>'<article class="calc-card"><h3>'+esc(s.name)+'</h3><strong>'+esc(s.local.weekday+' '+s.local.hour+':'+s.local.minute)+'</strong><p>'+s.start+':00–'+s.end+':00 local</p><small>'+(s.open?'Indicative open':'Outside indicative hours')+'</small><p data-session-countdown></p><small>'+esc(fmt.format(new Date(s.next)))+' ('+esc(displayZone)+')</small></article>').join('');
 }
 const countdowns=el.querySelectorAll('[data-session-countdown]');
 snapshot.forEach((s,i)=>{const seconds=Math.max(0,Math.ceil((s.next-now)/1000)),hours=Math.floor(seconds/3600),mins=Math.floor(seconds%3600/60),secs=seconds%60;const value=(s.open?'Closes':'Opens')+' in '+hours+'h '+String(mins).padStart(2,'0')+'m '+String(secs).padStart(2,'0')+'s';if(countdowns[i].textContent!==value)countdowns[i].textContent=value;});
 }
 zone.addEventListener('change',()=>{try{localStorage.setItem(preferenceKey,zone.value);}catch{}tick();});tick();const timer=setInterval(()=>{if(!el.isConnected)clearInterval(timer);else tick()},1000);
}
window.FXCalculators={list,inputs,calculate,sessionSnapshot,route(path){if(path==='/trading-tools'){page('Free Trading Tools','<p class="calc-intro">Free manual calculators. No login required. Use verified broker specifications.</p><div class="calc-grid">'+list.map(t=>a('/trading-tools/'+t[0],'<img class="v2-calc-icon" src="images/premium-v2/icon-'+({pip:'pip','position-size':'lot-size',margin:'margin',profit:'profit','risk-reward':'risk-reward','currency-converter':'currency-converter'}[t[0]]||'risk')+'.webp" alt=""><h3>'+esc(t[1])+'</h3><small>Open calculator →</small>','calc-card')).join('')+a('/trading-sessions','<h3>Trading Session Clock</h3><small>View sessions →</small>','calc-card')+'</div>');return true;}if(path==='/trading-sessions'){sessions();return true}const t=list.find(t=>path==='/trading-tools/'+t[0]);if(t){show(t);return true}return false;}};
})();
