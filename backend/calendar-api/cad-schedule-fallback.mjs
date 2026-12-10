export const CAD_SCHEDULE_SOURCE='https://www.bankofcanada.ca/2026/07/bank-canada-publishes-2027-schedule-policy-interest-rate-announcements-other-major-publications/';
export const CAD_SCHEDULE_CHECKED='2026-12-10';
const dates=['2026-09-02','2026-10-28','2026-12-09','2027-01-27','2027-03-03','2027-04-28','2027-06-02','2027-07-21','2027-09-08','2027-10-27','2027-12-08'];
// Dated official announcement fallback, not a live subscription. 09:45 ET is specified by the publisher.
function utc(date){
 const nominal=Date.parse(date+'T09:45:00Z');
 const fmt=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Toronto',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
 const valid=[4,5].map(h=>new Date(nominal+h*3600000)).filter(d=>{const parts=fmt.formatToParts(d);const get=k=>parts.find(p=>p.type===k)?.value;return [get('year'),get('month'),get('day')].join('-')===date&&get('hour')==='09'&&get('minute')==='45';});
 if(valid.length!==1)throw Error('Ambiguous policy announcement time');
 return valid[0].toISOString();
}
export function cadScheduleFallback(){
 return dates.map(date=>({date,utc:utc(date),currency:'CAD',name:'Bank of Canada interest rate announcement',provider:'Bank of Canada',url:CAD_SCHEDULE_SOURCE,impact:'High',attribution:'Source: Bank of Canada (schedule adapted)',scheduleChecked:CAD_SCHEDULE_CHECKED,scheduleUnconfirmed:true,cancelled:false}));
}
export function mergeCadSchedule(events){
 const rows=[...events],keys=new Set(events.filter(e=>e.currency==='CAD'&&e.provider==='Bank of Canada'&&e.name==='Bank of Canada interest rate announcement').map(e=>e.date));
 for(const row of cadScheduleFallback()){
  if(!keys.has(row.date)){rows.push(row);keys.add(row.date);}
 }
 return rows;
}
