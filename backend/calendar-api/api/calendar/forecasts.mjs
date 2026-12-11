import {acquire} from '../../narwhal-display.mjs';
const allowed=new Set(['https://forexbrokerupdates.com','https://www.forexbrokerupdates.com']);
let snapshot=null,pending=null,attempt=0;
const ttl=3600000;
export default async function handler(req,res){
 const origin=req.headers.origin;
 res.setHeader('Vary','Origin');res.setHeader('X-Content-Type-Options','nosniff');res.setHeader('Cache-Control','no-store');
 if(origin&&!allowed.has(origin))return res.status(403).json({error:'Origin not allowed'});
 if(origin)res.setHeader('Access-Control-Allow-Origin',origin);
 if(req.method==='OPTIONS'){res.setHeader('Access-Control-Allow-Methods','GET, OPTIONS');return res.status(204).end();}
 if(req.method!=='GET')return res.status(405).json({error:'Method not allowed'});
 // Vercel may populate routing metadata in req.query even for a bare path.
 // No query values are passed upstream: the server always uses the same bounded date window.
 if(new URL(req.url||'/api/calendar/forecasts','https://fx-broker-calendar-api.vercel.app').searchParams.size)return res.status(400).json({error:'Fixed display window only'});
 const now=Date.now();
 if(!snapshot||now-attempt>=ttl){
  if(!pending){attempt=now;pending=acquire({key:process.env.NARWHAL_API_KEY,now}).then(r=>({schema:1,status:r.status,generatedAt:new Date().toISOString(),events:r.rows})).catch(()=>({schema:1,status:'unavailable',generatedAt:new Date().toISOString(),events:[]})).then(r=>{snapshot=r;return r}).finally(()=>{pending=null});}
  await pending;
 }
 // Fixed-window shared cache; provider's prepaid free-credit limit is the hard billing stop.
 res.setHeader('Cache-Control','public, s-maxage=3600, stale-while-revalidate=60');
 return res.status(200).json(snapshot);
}
