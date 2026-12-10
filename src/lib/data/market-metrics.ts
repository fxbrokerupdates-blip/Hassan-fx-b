export const CURRENCIES = ["AUD","CAD","CHF","EUR","GBP","JPY","NZD","USD"] as const;
export type Rate = {currency:string;period:string;units_per_eur:number|string};
export type Cot = {currency:string;period:string;open_interest:number|string;asset_long:number|string;asset_short:number|string;leveraged_long:number|string;leveraged_short:number|string};
export const COT_CURRENCIES = CURRENCIES.filter(c=>c!=="USD");
export type RateSnapshot = {period:string;rates:Record<string,number>};
const DAY=86_400_000;
export function observationDate(period:string):number|null{
 if(typeof period!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(period))return null;
 const stamp=Date.parse(period+"T00:00:00Z");
 return Number.isFinite(stamp)&&new Date(stamp).toISOString().slice(0,10)===period?stamp:null;
}
export function observationStatus(period:string|undefined,maxAgeDays:number,asOf=new Date()):"unavailable"|"historical"|"recent"{
 const stamp=period?observationDate(period):null, today=observationDate(asOf.toISOString().slice(0,10));
 if(stamp===null||today===null||stamp>today)return "unavailable";
 return today-stamp>maxAgeDays*DAY?"historical":"recent";
}
export function observationLabel(period:string|undefined,maxAgeDays:number,asOf=new Date()){
 const status=observationStatus(period,maxAgeDays,asOf);
 return status==="unavailable"?"Observation unavailable":status==="historical"?"Historical snapshot · older than "+maxAgeDays+" days":"Recent published snapshot · not live";
}
function numeric(value:unknown):number|null{
 if(typeof value!=="number"&&typeof value!=="string")return null;
 if(typeof value==="string"&&!value.trim())return null;
 const n=Number(value);return Number.isFinite(n)?n:null;
}
export function contractCount(value:unknown):number|null{
 const n=numeric(value);return n!==null&&Number.isSafeInteger(n)&&n>=0?n:null;
}
export function rateSnapshots(rows:Rate[],asOf=new Date()):RateSnapshot[]{
 const grouped=new Map<string,Record<string,number>>(), invalid=new Set<string>();
 for(const row of rows){
  if(!CURRENCIES.some(c=>c===row.currency)||row.currency==="EUR")continue;
  if(observationStatus(row.period,3,asOf)==="unavailable")continue;
  const value=numeric(row.units_per_eur);
  if(value===null||value<=0){invalid.add(row.period);continue;}
  const rates=grouped.get(row.period)??{EUR:1};
  if(Object.hasOwn(rates,row.currency)&&rates[row.currency]!==value)invalid.add(row.period);
  rates[row.currency]=value;grouped.set(row.period,rates);
 }
 return [...grouped.entries()].filter(([period,rates])=>!invalid.has(period)&&CURRENCIES.every(c=>Number.isFinite(rates[c])&&rates[c]>0)).map(([period,rates])=>({period,rates})).sort((a,b)=>b.period.localeCompare(a.period));
}
export function crossRate(s:RateSnapshot,base:string,quote:string):number|null{
 const b=s.rates[base],q=s.rates[quote];if(!Number.isFinite(b)||b<=0||!Number.isFinite(q)||q<=0)return null;
 const ratio=q/b;return Number.isFinite(ratio)&&ratio>0?ratio:null;
}
export function crossChange(current:RateSnapshot,previous:RateSnapshot,base:string,quote:string):number|null{
 const a=crossRate(current,base,quote),b=crossRate(previous,base,quote);
 if(a===null||b===null)return null;
 const change=(a/b-1)*100;return Number.isFinite(change)&&change>-100?change:null;
}
/** Equal-weight geometric mean of each currency's seven bilateral changes.
 * Positive means appreciation versus the equal-weight basket; not a signal. */
export function currencyStrength(current:RateSnapshot,previous:RateSnapshot){
 return CURRENCIES.map(currency=>{
 const others=CURRENCIES.filter(c=>c!==currency);
 const changes=others.map(other=>crossChange(current,previous,currency,other));
 const strength=changes.some(x=>x===null)?null:100*Math.expm1(changes.reduce<number>((sum,x)=>sum+Math.log1p(x!/100),0)/others.length);
 return {currency,strength:strength!==null&&Number.isFinite(strength)?strength:null};
 }).sort((a,b)=>(b.strength??-Infinity)-(a.strength??-Infinity));
}
export function positioning(long:unknown,short:unknown){
 const l=contractCount(long),s=contractCount(short);if(l===null||s===null||!Number.isSafeInteger(l+s))return null;
 return {net:l-s,longPercent:l+s>0?100*l/(l+s):null};
}
export function cotSnapshots(rows:Cot[],asOf=new Date()){
 const grouped=new Map<string,Map<string,Cot>>(),invalid=new Set<string>();
 for(const row of rows){
  if(!COT_CURRENCIES.some(c=>c===row.currency)||observationStatus(row.period,10,asOf)==="unavailable")continue;
  const oi=contractCount(row.open_interest);
  if(oi===null||oi<=0||!positioning(row.asset_long,row.asset_short)||!positioning(row.leveraged_long,row.leveraged_short)||[row.asset_long,row.asset_short,row.leveraged_long,row.leveraged_short].some(v=>(contractCount(v)??Infinity)>oi)){invalid.add(row.period);continue;}
  const byCurrency=grouped.get(row.period)??new Map<string,Cot>();
  if(byCurrency.has(row.currency))invalid.add(row.period);
  byCurrency.set(row.currency,row);grouped.set(row.period,byCurrency);
 }
 return [...grouped.entries()].filter(([period,byCurrency])=>!invalid.has(period)&&COT_CURRENCIES.every(c=>byCurrency.has(c))).map(([period,byCurrency])=>({period,rows:COT_CURRENCIES.map(c=>byCurrency.get(c)!)})).sort((a,b)=>b.period.localeCompare(a.period));
}

/** Only the documented provider/indicator/area combinations are presented as official macro observations. */
export function validMacroObservation(row:{provider:string;area:string;indicator:string;period:string;value:unknown},asOf=new Date()):boolean{
 if(!["US","XM","GB","JP","CA","AU","NZ","CH"].includes(row.area)||observationStatus(row.period,365,asOf)==="unavailable")return false;
 const value=numeric(row.value);if(value===null||value< -100||value>1000)return false;
 if(row.provider==="BIS")return row.indicator==="policy_rate";
 if(row.provider==="ECB")return row.area==="XM"&&row.indicator==="deposit_rate";
 return row.provider==="World Bank"&&["inflation","gdp_growth","unemployment"].includes(row.indicator);
}
