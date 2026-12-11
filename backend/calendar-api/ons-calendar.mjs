// Official ONS release search API. Reuse under OGL v3.0 where applicable.
// https://developer.ons.gov.uk/search/search-releases/
export const ONS_SOURCE='https://www.ons.gov.uk/releasecalendar';
export function onsFeed(now, type='type-upcoming'){
 if(!['type-upcoming','type-published','type-cancelled'].includes(type))throw Error('Invalid release type');
 const url=new URL('https://api.beta.ons.gov.uk/v1/search/releases');
 const day=n=>new Date(now.getTime()+n*86400000).toISOString().slice(0,10);
 url.search=new URLSearchParams({limit:'1000',sort:'release_date_asc',fromDate:day(-31),toDate:day(61),'release-type':type,highlight:'false',census:'false'});
 return url.href;
}
const topics=[
 [/^consumer price inflation, uk:/i,'High'],
 [/^producer price inflation, uk:/i,'Medium'],
 [/^gdp monthly estimate, uk:/i,'High'],
 [/^gdp first quarterly estimate, uk:/i,'High'],
 [/^gdp quarterly national accounts, uk:/i,'High'],
 [/^labour market overview, uk:/i,'High'],
 [/^retail sales, great britain:/i,'High'],
 [/^uk trade:/i,'Medium'],
 [/^public sector finances, uk:/i,'Medium']
];
export function parseOnsCalendar(raw){
 const data=JSON.parse(raw);
 if(!Array.isArray(data.releases)||data.releases.length>1000)throw Error('Invalid ONS release response');
 const total=data.breakdown?.total;
 if(!Number.isInteger(total)||total<0||data.releases.length>=1000)throw Error('Incomplete ONS result');
 const rows=[],seen=new Set();
 for(const row of data.releases){
  const d=row?.description, name=d?.title;
  if(typeof name!=='string'||name.length>240||d.language==='cy'||d.census===true)continue;
  // Companion time-series publications are not independent market releases.
  if(/\btime\s*series\s*$/i.test(name))continue;
  const topic=topics.find(([pattern])=>pattern.test(name));if(!topic)continue;
  const uri=row.uri;
  if(typeof uri!=='string'||!/^\/releases\/[a-z0-9-]+$/i.test(uri)||seen.has(uri))throw Error('Invalid ONS release identity');
  const stamp=d.release_date||d.provisional_date;
  if(typeof stamp!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(stamp)||!Number.isFinite(Date.parse(stamp)))throw Error('Invalid ONS release date');
  const cancelled=d.cancelled===true, confirmed=d.finalised===true&&d.postponed!==true&&typeof d.release_date==='string';
  const date=new Intl.DateTimeFormat('en-CA',{timeZone:'Europe/London',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date(stamp));
  if(!/^\d{4}-\d{2}-\d{2}$/.test(date))throw Error('Invalid local date');
  seen.add(uri);
  rows.push({uid:'ons:'+uri,sequence:0,name:name.trim(),date,utc:confirmed?new Date(stamp).toISOString():null,currency:'GBP',provider:'ONS',impact:topic[1],url:'https://www.ons.gov.uk'+uri,cancelled,scheduleStatus:cancelled?'cancelled':d.postponed===true?'postponed':confirmed?'scheduled':'tentative'});
 }
 return rows;
}
