import {readFile} from 'node:fs/promises';
const allowed=new Set(['https://forexbrokerupdates.com','https://www.forexbrokerupdates.com']);
const snapshot=JSON.parse(await readFile(new URL('../../snapshot.json',import.meta.url),'utf8'));
export default function handler(req,res){
 const origin=req.headers.origin;
 res.setHeader('Vary','Origin');
 res.setHeader('X-Content-Type-Options','nosniff');
 res.setHeader('Cache-Control','no-store');
 if(origin&&!allowed.has(origin))return res.status(403).json({error:'Origin not allowed'});
 if(origin)res.setHeader('Access-Control-Allow-Origin',origin);
 if(req.method==='OPTIONS'){res.setHeader('Access-Control-Allow-Methods','GET, OPTIONS');res.setHeader('Access-Control-Max-Age','600');return res.status(204).end();}
 if(req.method!=='GET'){res.setHeader('Allow','GET, OPTIONS');return res.status(405).json({error:'Method not allowed'});}
 const now=new Date(),age=now.getTime()-Date.parse(snapshot.scheduleChecked+'T00:00:00Z');
 const stale=age>7*86400000||age<0;
 const events=snapshot.events.filter(e=>{const t=Date.parse(e.date);return t>=now.getTime()-31*86400000&&t<=now.getTime()+61*86400000;}).map(e=>{
 const upcoming=!e.utc?e.date>=now.toISOString().slice(0,10):Date.parse(e.utc)>now.getTime();
 return {...e,scheduleUnconfirmed:stale&&upcoming,cancelled:!!e.cancelled,actual:upcoming?undefined:e.actual,revisedPrevious:upcoming?undefined:e.revisedPrevious};
 });
 return res.status(200).json({schema:1,generatedAt:now.toISOString(),scheduleChecked:snapshot.scheduleChecked,sourceHealth:{BLS:{status:'Curated snapshot only',lastSuccess:null},BEA:{status:'Curated snapshot only',lastSuccess:null}},mode:'curated-only',events});
}
