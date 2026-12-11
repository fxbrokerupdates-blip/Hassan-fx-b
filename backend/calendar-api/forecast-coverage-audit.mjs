import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const source=readFileSync(new URL('../../pages/calendar-api.js',import.meta.url),'utf8');
const context={window:{},Intl,Date,URL};
vm.runInNewContext(source.replace('Object.freeze({mount,reset})','Object.freeze({mount,reset,forecastResponse,mergeForecast,coverage,range})'),context);
const {forecastResponse,mergeForecast,coverage,range}=context.window.FXCalendar;
async function read(url){
 const r=await fetch(url,{redirect:'error',signal:AbortSignal.timeout(25000),headers:{Accept:'application/json','User-Agent':'FXBrokerUpdates permitted coverage audit'}});
 if(!r.ok)throw Error('HTTP '+r.status);
 const text=await r.text();if(text.length>3000000)throw Error('response too large');return JSON.parse(text);
}
const [official,consensus]=await Promise.all([read('https://fx-broker-calendar-api.vercel.app/api/calendar/public'),read('https://showmytrades.com/api/public/calendar/v1?impact=all&days=30&format=json')]);
const now=Date.now();
if(official.schema!==1||!Array.isArray(official.events)||official.events.length>1000||Math.abs(now-Date.parse(official.generatedAt))>1800000)throw Error('Stale/invalid official response');
const {rows,generated}=forecastResponse(consensus,now);
const merged=mergeForecast(official.events,{rows,success:Math.min(now,generated),status:'available'},now);
const results={generatedAt:new Date(now).toISOString(),source:'ShowMyTrades display feed; not Investing.com/Forex Factory reference',providerEvents:rows.length,providerForecasts:rows.filter(e=>e.forecast).length,officialEvents:official.events.length,mergedEvents:merged.length,byWindow:{},byCurrency:{},byImpact:{}};
for(const mode of ['last-week','week','next-week'])results.byWindow[mode]=coverage(range(merged,mode,'Asia/Kuala_Lumpur',new Date(now)),now);
for(const currency of ['USD','EUR','GBP','JPY','CAD','AUD','NZD','CHF','CNY'])results.byCurrency[currency]=coverage(merged.filter(e=>e.currency===currency),now);
for(const impact of ['High','Medium','Low'])results.byImpact[impact]=coverage(merged.filter(e=>e.impact===impact),now);
// Classify every missing event conservatively: an empty field is not proof of no consensus.
const classification={normallyNoConsensusCandidate:0,unresolved:0};
const missingByImpact={High:0,Medium:0,Low:0};
const candidate=/\b(?:speech|speaks|speaking|holiday|market closed|testifies|testimony|minutes|press conference|auction|rig count|net positions|vote)\b/i;
for(const row of merged){
 if(row.cancelled||row.forecast)continue;
 classification[candidate.test(row.name)?'normallyNoConsensusCandidate':'unresolved']++;
 if(row.impact in missingByImpact)missingByImpact[row.impact]++;
}
results.missingClassification={...classification,missingByImpact,notes:'Name-based candidates only. Other events remain unresolved: missing source, not yet published, matching error or licensing status require independent reference evidence. No event eligibility inferred from empty forecast.'};
results.totalForecasts=merged.filter(e=>!e.cancelled&&e.forecast).length;
results.totalMissing=merged.filter(e=>!e.cancelled&&!e.forecast).length;
// Report aggregates without republishing a vendor event feed in CI logs.
for(const group of [results.byWindow,results.byCurrency,results.byImpact])for(const item of Object.values(group))delete item.missing;
console.log('CALENDAR_AUDIT '+JSON.stringify(results));
