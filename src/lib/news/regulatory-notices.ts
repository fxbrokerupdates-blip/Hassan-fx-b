/** Source recognition is for provenance and routing, not proof that a claim is true.
 * Keep the allowlist narrow: official regulator warning or enforcement notices only. */
const sources = [
  {name:"FCA",hosts:["www.fca.org.uk","fca.org.uk"],paths:["/news/warnings/"]},
  {name:"Securities Commission Malaysia",hosts:["www.sc.com.my","sc.com.my"],paths:["/resources/media/investor-alert-updates/"]},
  {name:"CySEC",hosts:["www.cysec.gov.cy","cysec.gov.cy"],paths:["/en-GB/investor-protection/warnings/"]},
  {name:"ASIC",hosts:["www.asic.gov.au","asic.gov.au"],paths:["/regulatory-resources/scams/investment-scam-alerts/"]},
] as const;
export function regulatorForNotice(raw:string|null|undefined):string|null {
  if(!raw)return null;
  try{
    const u=new URL(raw);
    if(u.protocol!=="https:"||u.username||u.password||u.port)return null;
    for(const s of sources){
      if((s.hosts as readonly string[]).includes(u.hostname)&&s.paths.some(p=>u.pathname.startsWith(p)&&u.pathname.length>p.length)&&!u.pathname.endsWith(".xml")) return s.name;
    }
  }catch{return null;}
  return null;
}
export function sameRegulatorHost(feed:string,notice:string):boolean{
  try{
    const a=new URL(feed),b=new URL(notice);
    return a.protocol==="https:"&&!a.username&&!a.password&&!a.port&&!!regulatorForNotice(notice)&&a.hostname.replace(/^www\./,"")===b.hostname.replace(/^www\./,"");
  }catch{return false;}
}
export function requiresRegulatorReview(sourceType:string):boolean{return sourceType==="regulator";}
export function isDatedNotice(date:string|null|undefined,now=Date.now()):boolean{
  if(!date)return false;
  const t=Date.parse(date);
  return Number.isFinite(t)&&t<=now;
}
