export const initial={balance:"1000",risk:"1",entry:"1.10",stop:"1.095",target:"1.11",contract:"100000",pip:"0.0001",conversion:"1",leverage:"100",lots:"0.02",step:"0.01"};
export function floorLots(raw:number,step:number):number|null{const n=raw/step;if(!Number.isFinite(n)||n>Number.MAX_SAFE_INTEGER)return null;const nearest=Math.round(n);const tolerance=Math.min(1e-9,Math.abs(n)*Number.EPSILON*64);return (Math.abs(n-nearest)<=tolerance?nearest:Math.floor(n))*step;}
export function calculateTrade(values:typeof initial,side:"buy"|"sell"){
 const read=(k:keyof typeof initial)=>values[k].trim()!==""&&Number.isFinite(Number(values[k]))&&Number(values[k])>0?Number(values[k]):null;
 const balance=read("balance"),risk=read("risk"),entry=read("entry"),stop=read("stop"),target=read("target"),contract=read("contract"),pip=read("pip"),conversion=read("conversion"),leverage=read("leverage"),lots=read("lots"),step=read("step");
 const validStop=entry!==null&&stop!==null&&(side==="buy"?stop<entry:stop>entry);
 const validTarget=entry!==null&&target!==null&&(side==="buy"?target>entry:target<entry);
 const distance=validStop?Math.abs(entry!-stop!):null;
 const riskCash=balance!==null&&risk!==null&&risk<=100?balance*risk/100:null;
 const perLot=distance!==null&&contract!==null&&conversion!==null?distance*contract*conversion:null;
 const raw=riskCash!==null&&perLot!==null&&perLot>0?riskCash/perLot:null;
 const size=raw!==null&&step!==null?floorLots(raw,step):null;
 const reward=validTarget?Math.abs(target!-entry!):null;
 const pnl=reward!==null&&contract!==null&&conversion!==null&&lots!==null?reward*contract*conversion*lots:null;
 const stopCash=perLot!==null&&lots!==null?perLot*lots:null;
 const margin=entry!==null&&contract!==null&&conversion!==null&&lots!==null&&leverage!==null?entry*contract*conversion*lots/leverage:null;
 const pipValue=pip!==null&&contract!==null&&conversion!==null&&lots!==null?pip*contract*conversion*lots:null;
return {validStop,riskCash,perLot,size,distance,pip,pipValue,margin,pnl,stopCash,reward};}
