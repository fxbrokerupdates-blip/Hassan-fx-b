// Real Auth and actual existing calendar collector execution. No intercepted responses.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import handler from '../../backend/calendar-api/api/calendar/admin.mjs';
import {BLS_FEED,BEA_FEED,parseBlsCalendar,parseBeaCalendar} from '../../backend/calendar-api/official-calendar.mjs';
process.env.FX_LOCAL_ACCEPTANCE='1';
const file='/tmp/fx-assignment002d-tokens.json';
const tokens=JSON.parse(await readFile(file,'utf8'));
// The disposable workflow removes its temporary test data in the final cleanup step.
async function request(token,body,origin='http://localhost:3100'){
 let code=200,result;
 const req={method:'POST',headers:{origin,...(token?{authorization:'Bearer '+token}:{})},body};
 const res={setHeader(){},status(n){code=n;return this},json(d){result=d;return this},end(){return this}};
 await handler(req,res);return {code,result};
}
for(const [token,expected] of [[null,401],[tokens.member,403],[tokens.admin.slice(0,-8)+'badtoken',401]]){
 const r=await request(token,{action:'collect_due'});assert.equal(r.code,expected);
}
assert.equal((await request(tokens.admin,{action:'collect_due',url:'https://example.invalid'})).code,400);
assert.equal((await request(tokens.admin,{action:'collect_due'},'https://example.invalid')).code,403);
console.log('PASS calendar real JWT authorization, member denial, fixed request schema and origin');
const res=await request(tokens.admin,{action:'collect_due'});
assert.equal(res.code,200,JSON.stringify(res.result));
assert.equal(res.result.action,'collect_due');
assert.ok(Array.isArray(res.result.sources));
console.log('PASS authorized existing due-collector execution contract');
const successes=res.result.sources.filter(x=>x.status==='success'&&x.lastSuccess&&x.events>0);
console.log('CALENDAR actual collector source results',JSON.stringify(successes));
let verified=0;
for(const [name,url,parse] of [['BLS',BLS_FEED,parseBlsCalendar],['BEA',BEA_FEED,parseBeaCalendar]]){
 try{
  const response=await fetch(url,{redirect:'error',signal:AbortSignal.timeout(12000),headers:{Accept:'text/calendar','User-Agent':'FXBrokerUpdates calendar subscription'}});
  if(!response.ok)throw Error('HTTP '+response.status);
  const text=await response.text();if(text.length>2000000)throw Error('Response too large');
  const rows=parse(text);if(!Array.isArray(rows)||!rows.length)throw Error('No valid events');
  verified++;console.log('PASS live official '+name+' retrieval, validated events='+rows.length);
 }catch(error){console.log('BLOCKED live official '+name+' retrieval: '+String(error.message).slice(0,160))}
}
if(!verified&&!successes.length){
 console.log('BLOCKED live external calendar source retrieval; no successful retrieval counted');
 // Separate result from authenticated administration acceptance.
 process.exitCode=2;
}else console.log('PASS at least one actual permitted external source returned parsed events');
