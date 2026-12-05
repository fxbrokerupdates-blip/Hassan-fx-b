export const initial={balance:"1000",risk:"1",entry:"1.10",stop:"1.095",target:"1.11",contract:"100000",pip:"0.0001",conversion:"1",leverage:"100",lots:"0.02",step:"0.01"};
export function floorLots(raw:number,step:number):number|null{const n=raw/step;if(!Number.isFinite(n)||n>Number.MAX_SAFE_INTEGER||n<0||step<=0)return null;return Math.floor(n)*step;}
// Decimal rational arithmetic for the lot boundary. Binary subtraction can make
// an exact 50-pip stop look slightly larger and incorrectly halve a 0.02-lot trade.
type Fraction={n:bigint;d:bigint};
function decimal(s:string):Fraction|null{
 const x=s.trim().match(/^\+?(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$/);
 if(!x||!(x[1]||x[2]))return null;
 const digits=(x[1]??"")+(x[2]??"");const exp=Number(x[3]??0)-(x[2]?.length??0);
 if(digits.length>100||!Number.isInteger(exp)||Math.abs(exp)>100)return null;
 const n=BigInt(digits);if(n<=0n)return null;
 return exp>=0?{n:n*10n**BigInt(exp),d:1n}:{n,d:10n**BigInt(-exp)};
}
function exactLots(v:typeof initial):number|null{
 const a=decimal(v.balance),r=decimal(v.risk),e=decimal(v.entry),s=decimal(v.stop),c=decimal(v.contract),q=decimal(v.conversion),step=decimal(v.step);
 if(!a||!r||!e||!s||!c||!q||!step)return null;
 let diff=e.n*s.d-s.n*e.d;if(diff<0n)diff=-diff;if(!diff)return null;
 const numerator=a.n*r.n*e.d*s.d*c.d*q.d*step.d;
 const denominator=a.d*r.d*100n*diff*c.n*q.n*step.n;
 const count=numerator/denominator;if(count>BigInt(Number.MAX_SAFE_INTEGER))return null;
 const result=Number(count)*Number(v.step);return Number.isFinite(result)?result:null;
}
export function calculateTrade(values:typeof initial,side:"buy"|"sell"){
 const read=(k:keyof typeof initial)=>values[k].trim()!==""&&Number.isFinite(Number(values[k]))&&Number(values[k])>0&&Number(values[k])<=1e12?Number(values[k]):null;
 const balance=read("balance"),risk=read("risk"),entry=read("entry"),stop=read("stop"),target=read("target"),contract=read("contract"),pip=read("pip"),conversion=read("conversion"),leverage=read("leverage"),lots=read("lots"),step=read("step");
 const validStop=entry!==null&&stop!==null&&(side==="buy"?stop<entry:stop>entry);
 const validTarget=entry!==null&&target!==null&&(side==="buy"?target>entry:target<entry);
 const distance=validStop?Math.abs(entry!-stop!):null;
 const riskCash=balance!==null&&risk!==null&&risk<=100?balance*risk/100:null;
 const perLot=distance!==null&&contract!==null&&conversion!==null?distance*contract*conversion:null;
 const raw=riskCash!==null&&perLot!==null&&perLot>0?riskCash/perLot:null;
 const size=raw!==null&&step!==null?exactLots(values):null;
 const reward=validTarget?Math.abs(target!-entry!):null;
 const pnl=reward!==null&&contract!==null&&conversion!==null&&lots!==null?reward*contract*conversion*lots:null;
 const stopCash=perLot!==null&&lots!==null?perLot*lots:null;
 const margin=entry!==null&&contract!==null&&conversion!==null&&lots!==null&&leverage!==null?entry*contract*conversion*lots/leverage:null;
 const pipValue=pip!==null&&contract!==null&&conversion!==null&&lots!==null?pip*contract*conversion*lots:null;
return {validStop,riskCash,perLot,size,distance,pip,pipValue,margin,pnl,stopCash,reward};}
