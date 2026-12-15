// Candidate: authenticated, fixed publisher allowlist, no redirect following or arbitrary URLs.
const allowed=new Set([
 "https://www.cftc.gov/RSS/RSSGP/rssgp.xml",
 "https://www.sec.gov/news/pressreleases.rss",
 "https://www.census.gov/economic-indicators/indicator.xml",
 "https://www.federalreserve.gov/feeds/press_monetary.xml",
 "https://www.rba.gov.au/rss/rss-cb-media-releases.xml",
 "https://www.bankofcanada.ca/content_type/press-releases/feed/",
 ...["hm-treasury","hm-revenue-customs","department-for-business-and-trade","competition-and-markets-authority","uk-export-finance"].map(s=>"https://www.gov.uk/search/news-and-communications.atom?organisations%5B%5D="+s)
]);
const UA="FXBrokerUpdatesBot/1.0 (+https://www.forexbrokerupdates.com/about/)";
const maxBytes=2000000;
const response=(status:number,obj:unknown)=>new Response(JSON.stringify(obj),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
async function readBounded(r:Response,limit:number){
 if(Number(r.headers.get("content-length")||0)>limit)throw Error("oversize");
 const reader=r.body?.getReader();if(!reader)return "";
 const chunks:Uint8Array[]=[];let total=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;total+=value.length;if(total>limit)throw Error("oversize");chunks.push(value);}}
 finally{await reader.cancel().catch(()=>{});}
 const buf=new Uint8Array(total);let pos=0;for(const chunk of chunks){buf.set(chunk,pos);pos+=chunk.length;}
 return new TextDecoder("utf-8",{fatal:true}).decode(buf);
}
function robotsAllowed(text:string,url:string){
 const groups:{agents:string[];rules:[string,string][]}[]=[];let agents:string[]=[],rules:[string,string][]=[],directives=false;
 for(const raw of text.split(/\r?\n/)){const line=raw.split("#",1)[0].trim(),idx=line.indexOf(":");if(idx<0)continue;const k=line.slice(0,idx).trim().toLowerCase(),v=line.slice(idx+1).trim();
 if(k==="user-agent"){if(directives){groups.push({agents,rules});agents=[];rules=[];directives=false;}agents.push(v.toLowerCase());}
 else if(agents.length&&["allow","disallow","crawl-delay","request-rate"].includes(k)){rules.push([k,v]);directives=true;}}
 if(agents.length)groups.push({agents,rules});
 const scores=groups.map(g=>({score:Math.max(-1,...g.agents.filter(a=>a==="*"||a&&"fxbrokerupdatesbot".includes(a)).map(a=>a==="*"?0:a.length)),rules:g.rules}));
 const best=Math.max(-1,...scores.map(g=>g.score));if(best<0)return true;
 const selected=scores.filter(g=>g.score===best).flatMap(g=>g.rules);
 if(selected.some(([k,v])=>["crawl-delay","request-rate"].includes(k)&&v))return false;
 const u=new URL(url);const norm=(s:string)=>s.replace(/%([0-9a-f]{2})/gi,(m,h)=>{const c=String.fromCharCode(parseInt(h,16));return /[A-Za-z0-9._~-]/.test(c)?c:m.toUpperCase();});
 const path=norm(u.pathname+u.search);let longest=-1,allow=true;
 for(const [k,v] of selected){if(!v||!["allow","disallow"].includes(k))continue;const rule=norm(v),end=rule.endsWith("$"),base=end?rule.slice(0,-1):rule;const esc=(s:string)=>s.replace(/[.*+?^$(){}|[\]\\]/g,"\\$&");const pattern="^"+base.split("*").map(esc).join(".*")+(end?"$":"");const len=base.replace(/\*/g,"").length;if(new RegExp(pattern).test(path)&&(len>longest||len===longest&&k==="allow")){longest=len;allow=k==="allow";}}
 return allow;
}
async function get(url:string,limit:number){
 const r=await fetch(url,{method:"GET",redirect:"error",signal:AbortSignal.timeout(7000),headers:{"User-Agent":UA,"Accept":"application/rss+xml, application/atom+xml, application/xml, text/plain"}});
 if(r.status===200&&limit===maxBytes&&!/xml|rss|atom/i.test(r.headers.get("content-type")||"")){await r.body?.cancel();throw Error("invalid_feed_content_type");}
 const text=r.status===200?await readBounded(r,limit):"";if(r.status!==200)await r.body?.cancel().catch(()=>{});
 return {status:r.status,text};
}
async function rpc(name:string,body:unknown){
 const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!base||!key)throw Error("Server configuration unavailable");
 const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(8000),headers:{"Content-Type":"application/json","apikey":key,"Authorization":"Bearer "+key},body:JSON.stringify(body)});
 if(!r.ok){await r.body?.cancel().catch(()=>{});throw Error("database_rpc_"+r.status);}
 return await r.json();
}
type Claim={source_id:string;endpoint:string;lease:string;policy_allowed?:boolean};
// GOV.UK returns an empty withdrawn_notice object for live content. Reject actual notices and unknown shapes.
function isWithdrawn(doc:any){
 const notice=doc.withdrawn_notice;
 return doc.withdrawn===true||!(notice===undefined||notice===null||(typeof notice==="object"&&!Array.isArray(notice)&&Object.keys(notice).length===0));
}
async function govEnrich(c:Claim,atom:string,robots:string){
 const candidates=await rpc("news_engine_gov_candidates",{p_source:c.source_id,p_lease:c.lease,p_xml:atom});
 if(!Array.isArray(candidates)||candidates.length>3)throw Error("invalid_candidates");
 const org=new URL(c.endpoint).searchParams.get("organisations[]");
 const items:string[]=[];let restricted=0,unavailable=0,identity=0,dateRejected=0;
 const escape=(x:string)=>x.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;");
 for(const link of candidates){
  if(typeof link!=="string"||!/^https:\/\/www\.gov\.uk\/government\/(news|speeches)\/[a-z0-9-]+$/.test(link))continue;
  const path=new URL(link).pathname,url="https://www.gov.uk/api/content"+path;
  if(!robotsAllowed(robots,url)){restricted++;continue;}
  try{
   const res=await fetch(url,{method:"GET",redirect:"error",signal:AbortSignal.timeout(3000),headers:{"User-Agent":UA,"Accept":"application/json"}});
   if(res.status!==200){unavailable++;await res.body?.cancel().catch(()=>{});continue;}
   const doc=JSON.parse(await readBounded(res,maxBytes));
   const primary=Array.isArray(doc.links?.primary_publishing_organisation)?doc.links.primary_publishing_organisation:[];
   // New scoped group policies require an independent primary publisher, not a co-tag.
   const orgs=c.policy_allowed===true?primary:[...(Array.isArray(doc.links?.organisations)?doc.links.organisations:[]),...primary];
   if(doc.base_path!==path||doc.locale!=="en"||isWithdrawn(doc)||!orgs.some(x=>x?.base_path==="/government/organisations/"+org)){identity++;continue;}
   if(typeof doc.title!=="string"||typeof doc.first_published_at!=="string"||!/T.*(?:Z|[+-]\d{2}:\d{2})$/.test(doc.first_published_at))continue;
   const d=Date.parse(doc.first_published_at);
   if(!Number.isFinite(d)||d<Date.now()-30*86400000||d>Date.now()+300000){dateRejected++;continue;}
   items.push("<item><title>"+escape(doc.title)+"</title><link>"+escape(link)+"</link><pubDate>"+escape(doc.first_published_at)+"</pubDate></item>");
  }catch{continue;}
 }
 return {xml:"<rss><channel>"+items.join("")+"</channel></rss>",status:items.length?"ok":restricted?"robots_restricted":candidates.length===0?"no_eligible_atom_links":identity?"publisher_identity_unconfirmed":dateRejected?"no_current_original_dates":unavailable?"content_api_unavailable":"no_verified_content_items"};
}
// ONS document reporting uses the already-held feed lease, reviewed host and robots decision.
async function onsReport(c:Claim,robots:string){
 let j:any;try{j=await rpc("news_ons_document_claim",{p_source:c.source_id,p_lease:c.lease});}catch{return {status:"claim_failed"};}
 if(!j)return {status:"not_due"};
 const finish=(status:string,html:string|null=null,hash:string|null=null)=>rpc("news_ons_document_finish",{p_source:c.source_id,p_lease:c.lease,p_id:j.id,p_status:status,p_html:html,p_hash:hash});
 try{
  if(typeof j.url!=="string"||!/^https:\/\/www\.ons\.gov\.uk\/(?:economy\/grossdomesticproductgdp\/bulletins\/gdpmonthlyestimateuk|economy\/economicoutputandproductivity\/output\/bulletins\/indexofproduction|economy\/nationalaccounts\/balanceofpayments\/bulletins\/uktrade|employmentandlabourmarket\/peopleinwork\/employmentandemployeetypes\/bulletins\/uklabourmarket)\/[a-z]+\d{4}$/.test(j.url)||!robotsAllowed(robots,j.url))return await finish("robots_or_url");
  const res=await fetch(j.url,{method:"GET",redirect:"manual",signal:AbortSignal.timeout(6000),headers:{"User-Agent":UA,"Accept":"text/html"}});
  if(res.status!==200||res.url!==j.url||!/text\/html/i.test(res.headers.get("content-type")||"")){await res.body?.cancel().catch(()=>{});return await finish(res.status>=500&&res.status<=599?"temporary_http":"access_or_identity");}
  const html=await readBounded(res,maxBytes);
  const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(html)))).map(x=>x.toString(16).padStart(2,"0")).join("");
  return await finish("ok",html,hash);
 }catch(e){try{return await finish(e instanceof DOMException&&e.name==="TimeoutError"?"timeout":"verification_failed");}catch{return {status:"finish_failed"};}}
}

// Official future schedule: same verified ONS host lease, one attempt per day.
async function onsSchedule(c:Claim,robots:string){
 const url="https://www.ons.gov.uk/releasecalendar?page=1&release-type=type-upcoming";
 if(!robotsAllowed(robots,url))return {status:"robots_restricted"};
 try{
  if(!await rpc("news_ons_schedule_claim",{p_source:c.source_id,p_lease:c.lease}))return {status:"not_due"};
 }catch{return {status:"claim_failed"};}
 const finish=(html:string|null,hash:string|null)=>rpc("news_ons_schedule_finish",{p_source:c.source_id,p_lease:c.lease,p_html:html,p_hash:hash});
 try{
  const res=await fetch(url,{method:"GET",redirect:"manual",signal:AbortSignal.timeout(6000),headers:{"User-Agent":UA,"Accept":"text/html"}});
  if(res.status!==200||res.url!==url||!/text\/html/i.test(res.headers.get("content-type")||"")){await res.body?.cancel().catch(()=>{});return await finish(null,null);}
  const html=await readBounded(res,maxBytes);
  const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(html)))).map(x=>x.toString(16).padStart(2,"0")).join("");
  return await finish(html,hash);
 }catch{try{return await finish(null,null);}catch{return {status:"finish_failed"};}}
}

// Official BLS future schedule, sharing the current source lease. No pre-release document fetch.
async function blsSchedule(c:Claim,robots:string){
 const url="https://www.bls.gov/schedule/news_release/bls.ics";
 if(!robotsAllowed(robots,url))return {status:"robots_restricted"};
 try{if(!await rpc("news_bls_schedule_claim",{p_source:c.source_id,p_lease:c.lease}))return {status:"not_due"};}catch{return {status:"claim_failed"};}
 const finish=(ical:string|null,hash:string|null)=>rpc("news_bls_schedule_finish",{p_source:c.source_id,p_lease:c.lease,p_ical:ical,p_hash:hash});
 try{
  const res=await fetch(url,{method:"GET",redirect:"manual",signal:AbortSignal.timeout(6000),headers:{"User-Agent":UA,"Accept":"text/calendar,application/octet-stream"}});
  if(res.status!==200||res.url!==url||!/text\/calendar|application\/octet-stream/i.test(res.headers.get("content-type")||"")){await res.body?.cancel().catch(()=>{});return await finish(null,null);}
  const ical=await readBounded(res,maxBytes);
  const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(ical)))).map(x=>x.toString(16).padStart(2,"0")).join("");
  return await finish(ical,hash);
 }catch{try{return await finish(null,null);}catch{return {status:"finish_failed"};}}
}

async function collect(c:Claim){
 let status="transport_failed",http:number|null=null,xml:string|null=null,fetchCompletedAt:string|null=null,onsRobots:string|null=null;
 try{
 if(!allowed.has(c.endpoint)&&!(c.policy_allowed===true&&/^https:\/\/(?:www\.)?[a-z0-9.-]+\/(?:[^\s<>@\\]*)$/i.test(c.endpoint)&&!new URL(c.endpoint).port&&!new URL(c.endpoint).username&&!new URL(c.endpoint).password))status="not_allowlisted";
 else{
 const robots=await get(new URL(c.endpoint).origin+"/robots.txt",256000);
 if(robots.status!==404&&(robots.status!==200||!robotsAllowed(robots.text,c.endpoint)))status="robots_restricted";
 else{const feed=await get(c.endpoint,maxBytes);if(feed.status===200)fetchCompletedAt=new Date().toISOString();http=feed.status;status=http===200?"ok":"http_failed";xml=http===200?feed.text:null;if(xml&&new URL(c.endpoint).hostname==="www.gov.uk"){const enriched=await govEnrich(c,xml,robots.text);xml=enriched.xml;status=enriched.status;}if(xml&&status==="ok"&&new URL(c.endpoint).hostname==="www.ons.gov.uk"){onsRobots=robots.text;}if(xml&&status==="ok"&&new URL(c.endpoint).hostname==="www.bls.gov"&&robots.status===200){await blsSchedule(c,robots.text);}}
 }}catch{status="transport_failed";}
 try{const result=await rpc("news_engine_edge_finish_v2",{p_source:c.source_id,p_lease:c.lease,p_status:status,p_http:http,p_xml:xml,p_fetch_completed_at:fetchCompletedAt});if(onsRobots!==null&&result?.status==="success"){const report=await onsReport(c,onsRobots);const schedule=report?.status==='not_due'?await onsSchedule(c,onsRobots):{status:'deferred_for_report'};return {...result,ons_report:report,ons_schedule:schedule};}return result;}
 catch{return {status:"database_finish_failed"};}
}

// Narrow first-party low-risk SEC policy; no market-impact or numerical inference.
// An announcement must match its canonical URL, feed date, release ID and explicit facts.
async function autoReport(j:any,robots:string){
 const reject=(reason:string)=>rpc("news_auto_report_finish",{p_id:j.id,p_lease:j.lease,p_result:{status:"review",reason}});
 try{
 if(typeof j.url!=="string"||!/^https:\/\/www\.sec\.gov\/newsroom\/press-releases\/[0-9]{4}-[0-9]+-[a-z0-9-]+$/.test(j.url)||!robotsAllowed(robots,j.url))return reject("robots_or_url");
 const res=await fetch(j.url,{method:"GET",redirect:"error",signal:AbortSignal.timeout(6000),headers:{"User-Agent":UA,"Accept":"text/html"}});
 if(res.status!==200||!/text\/html/i.test(res.headers.get("content-type")||"")){await res.body?.cancel();return reject("source_unavailable");}
 const html=await readBounded(res,maxBytes);
 if(!html.includes('rel="canonical" href="'+j.url+'"'))return reject("canonical_mismatch");
 const text=html.replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi," ").replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi," ").replace(/<[^>]+>/g," ").replace(/&nbsp;|&#160;/gi," ").replace(/&amp;/gi,"&").replace(/\s+/g," ").trim();
 const release=j.url.match(/\/([0-9]{4}-[0-9]+)-/)?.[1];
 const body=text.slice(Math.max(0,text.indexOf("For Immediate Release")),text.indexOf("###")>0?text.indexOf("###"):undefined);
 const m=body.match(/^For Immediate Release ([0-9]{4}-[0-9]+) Washington D\.C\., ([A-Z][a-z]{2,8}\.? \d{1,2}, \d{4})\s*[—–-]/);
 if(!m||m[1]!==release||!text.includes(j.title))return reject("release_identity");
 const d=new Date(j.date),date=new Date(m[2]);if(!Number.isFinite(d.getTime())||!Number.isFinite(date.getTime()))return reject("date");
 const parts=new Intl.DateTimeFormat("en-US",{timeZone:"America/New_York",year:"numeric",month:"2-digit",day:"2-digit"}).format(d);
 const parts2=new Intl.DateTimeFormat("en-US",{timeZone:"UTC",year:"numeric",month:"2-digit",day:"2-digit"}).format(date);
 if(parts!==parts2)return reject("date_mismatch");
 let title="",summary="",report="",policy="";
 const releaseDate=m[2].replace(".","");
 if(j.title==="SEC Seeks Candidates for Membership on the Investor Advisory Committee"){
  const deadline=body.match(/deadline for submission[^.]{0,200} is (?:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday), ([A-Z][a-z]+ \d{1,2}, \d{4})/i)?.[1];
  if(!deadline||!Number.isFinite(Date.parse(deadline))||Date.parse(deadline)<date.getTime()||!/at-large membership positions/i.test(body)||!/advise and consult with the Commission/i.test(body)||!/investor interests/i.test(body))return reject("committee_facts_missing");
  policy="sec_iac_v1";title="SEC opens applications for investor advisory committee";summary="The SEC is seeking candidates for open investor advisory committee positions, with applications due "+deadline+".";
  report="The US Securities and Exchange Commission announced on "+releaseDate+" that it is recruiting candidates for at-large positions on its Investor Advisory Committee. The committee advises the regulator on priorities for securities regulation, investment products and investor protection. Interested candidates should consult the official release for application requirements before the "+deadline+" deadline. This recruitment notice does not announce new securities rules.";
 }else if(j.title==="SEC Publishes Staff Report on Capital-Raising Dynamics"){
  const y=body.match(/its\s+(\d{4}) staff report/i)?.[1];
  if(!y||y!==release?.split("-")[0]||!/delivered to Congress/i.test(body)||!/three company lifecycle stages/i.test(body)||!/Initial public offerings and small public companies/i.test(body)||!/Mature and later-stage businesses/i.test(body))return reject("report_facts_missing");
  policy="sec_capital_report_v1";title="SEC releases "+y+" small-business capital formation report";summary="The SEC has delivered its "+y+" staff report on financing conditions across different business development stages to Congress.";
  report="On "+releaseDate+", the SEC announced publication of its "+y+" staff report on small-business capital formation and delivery of the report to Congress. The publication organizes capital-raising information around early-stage businesses, later-stage companies, and initial public offerings and small listed businesses. The release describes a research resource, rather than an adopted financing rule. Readers can consult the linked official publication for underlying data.";
 }else if(["SEC Proposes Amendments to Reduce Burdens and Streamline Reporting of Securities Loans, Short Positions","SEC Proposes Amendments to Modernize Investment Adviser Recordkeeping Rule and Address Off-Channel Communications by Investment Advisers, Broker-Dealers, and Other Registrants","SEC Proposes Amendments to Broker-Dealer Financial Responsibility Requirements for Crypto Assets"].includes(j.title)){
  const proposals=[{"original":"SEC Proposes Amendments to Reduce Burdens and Streamline Reporting of Securities Loans, Short Positions","label":"securities loans and short-position reporting","scope":"securities lending and short-position reporting","facts":["securities loan","short position"]},{"original":"SEC Proposes Amendments to Modernize Investment Adviser Recordkeeping Rule and Address Off-Channel Communications by Investment Advisers, Broker-Dealers, and Other Registrants","label":"investment adviser recordkeeping and off-channel communications","scope":"recordkeeping and communications by registered financial firms","facts":["recordkeeping","off-channel communications","broker-dealer"]},{"original":"SEC Proposes Amendments to Broker-Dealer Financial Responsibility Requirements for Crypto Assets","label":"broker-dealer financial responsibility for crypto assets","scope":"financial responsibility rules applicable to broker-dealers and crypto assets","facts":["broker-dealer","financial responsibility","crypto asset"]}];
  const proposal=proposals.find(p=>p.original===j.title);
  const normalized=body.toLowerCase().replace(/[\u2010-\u2015]/g,"-");
  if(!proposal||!(/propos(?:ed|es|al|ing)/i.test(body))||!proposal.facts.every(f=>normalized.includes(f))||!/amendments?/i.test(body))return reject("proposal_facts_missing");
  policy="sec_rule_proposal_v1";
  title="SEC proposes changes to "+proposal.label;
  summary="The U.S. Securities and Exchange Commission announced proposed amendments concerning "+proposal.scope+".";
  report="On "+releaseDate+", the U.S. Securities and Exchange Commission announced a proposal addressing "+proposal.scope+". The announcement describes amendments under consideration. The distinction matters: this release concerns a proposal, rather than confirmation that the proposed changes have been adopted. Readers should consult the official announcement and its linked rulemaking materials for the precise scope, conditions and any applicable comment procedures. No effective date, market reaction or compliance obligation is inferred from the announcement alone.";
 }else{
  const name=j.title.match(/^SEC Appoints ([A-Za-z .-]{3,80}) to Second Term on PCAOB$/)?.[1];
  const until=body.match(/second term will run until ([A-Z][a-z]{2,8}\.? \d{1,2}, \d{4})/i)?.[1];
  if(!name||!until||!Number.isFinite(Date.parse(until))||Date.parse(until)<date.getTime()||!body.includes("appointment of "+name+" to a second term")||!/Public Company Accounting Oversight Board/i.test(body)||!/subject to oversight by the SEC/i.test(body))return reject("appointment_facts_missing");
  policy="sec_pcaob_reappointment_v1";title="SEC reappoints "+name+" to audit oversight board";summary="The SEC announced a second term for "+name+" on the Public Company Accounting Oversight Board.";
  report="The US securities regulator announced on "+releaseDate+" that "+name+" will serve a second term on the Public Company Accounting Oversight Board. The official announcement specifies that the term will run through "+until+". The board is responsible for oversight of registered public accounting firms and operates under SEC supervision. The release concerns board membership, not a change to accounting or broker-dealer regulation.";
 }
 report+=" Source: SEC release "+release+".";
 const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(html)))).map(x=>x.toString(16).padStart(2,"0")).join("");
 return rpc("news_auto_report_finish",{p_id:j.id,p_lease:j.lease,p_result:{status:"verified",url:j.url,policy,hash,title,summary,body:report}});
 }catch{return reject("source_verification_failed");}
}
async function autoReports(token:string){
 try{
 const jobs=await rpc("news_auto_report_claim",{p_token:token});
 if(!Array.isArray(jobs)||jobs.length>3||!jobs.length)return [];
 const robots=await get("https://www.sec.gov/robots.txt",256000);
 if(robots.status!==200&&robots.status!==404)return [];
 const results=[];for(const j of jobs)results.push(await autoReport(j,robots.text));return results;
 }catch{return [{status:"auto_report_unavailable"}];}
}

Deno.serve(async(req)=>{
 if(req.method!=="POST")return response(405,{error:"method"});
 let token:string;
 try{const body=JSON.parse(await readBounded(new Response(req.body,{headers:req.headers}),1024));token=body.token;if(typeof token!=="string"||!/^[0-9a-f]{64}$/.test(token))return response(403,{error:"unauthorized"});}
 catch{return response(403,{error:"unauthorized"});}
 let claimed:Claim[];
 try{claimed=await rpc("news_engine_edge_claim",{p_token:token});}
 catch{return response(403,{error:"unauthorized_or_unavailable"});}
 if(!Array.isArray(claimed)||claimed.length>3)return response(500,{error:"claim_invalid"});
 const results=await Promise.all(claimed.map(collect));
 const reports=await autoReports(token);
 return response(results.some(r=>r.status==="database_finish_failed")||reports.some(r=>r.status==="auto_report_unavailable")?503:200,{claimed:claimed.length,results,reports});
});