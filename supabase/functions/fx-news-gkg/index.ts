// Data: The GDELT Project (https://www.gdeltproject.org/).
// Official bulk GKG distribution, separate from rate-limited DOC API. No publisher fetches.
const HOST="https://data.gdeltproject.org",MAX=12000000,UNZIP=40000000,DEC=new TextDecoder("utf-8");
const response=(status:number,obj:unknown)=>new Response(JSON.stringify(obj),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
async function read(stream:ReadableStream<Uint8Array>|null,limit:number){if(!stream)return new Uint8Array();const reader=stream.getReader();let n=0;const chunks:Uint8Array[]=[];try{for(;;){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>limit)throw Error("size");chunks.push(x.value);}}finally{await reader.cancel().catch(()=>{});}const out=new Uint8Array(n);let i=0;for(const c of chunks){out.set(c,i);i+=c.length;}return out;}
async function rpc(name:string,payload:unknown){const base=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!base||!key)throw Error("config");const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(7000),headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify(payload)});if(!r.ok){await r.body?.cancel();throw Error("rpc");}return JSON.parse(DEC.decode(await read(r.body,2000000)));}
const table=Uint32Array.from({length:256},(_,i)=>{let c=i;for(let j=0;j<8;j++)c=(c&1)?0xedb88320^(c>>>1):c>>>1;return c>>>0;});
function crc32(raw:Uint8Array){let c=0xffffffff;for(const b of raw)c=table[(c^b)&255]^(c>>>8);return(c^0xffffffff)>>>0;}
async function unzip(raw:Uint8Array,file:string){const d=new DataView(raw.buffer,raw.byteOffset,raw.byteLength);let e=-1;
 for(let i=raw.length-22;i>=Math.max(0,raw.length-65557);i--)if(d.getUint32(i,true)===0x06054b50&&i+22+d.getUint16(i+20,true)===raw.length){e=i;break;}
 if(e<0||d.getUint16(e+4,true)!==0||d.getUint16(e+6,true)!==0||d.getUint16(e+8,true)!==1||d.getUint16(e+10,true)!==1)throw Error("zip_structure");
 const c=d.getUint32(e+16,true);if(c+46>e||d.getUint32(c,true)!==0x02014b50)throw Error("zip_directory");
 const flags=d.getUint16(c+8,true),method=d.getUint16(c+10,true),crc=d.getUint32(c+16,true),size=d.getUint32(c+20,true),expanded=d.getUint32(c+24,true),nameLen=d.getUint16(c+28,true),local=d.getUint32(c+42,true);
 if(flags&1||method!==8||size>MAX||expanded>UNZIP||c+46+nameLen>e||DEC.decode(raw.subarray(c+46,c+46+nameLen))!==file+".gkg.csv"||local+30>c||d.getUint32(local,true)!==0x04034b50)throw Error("zip_entry");
 const offset=local+30+d.getUint16(local+26,true)+d.getUint16(local+28,true);if(offset+size>c)throw Error("zip_size");
 const out=await read(new Blob([raw.slice(offset,offset+size)]).stream().pipeThrough(new DecompressionStream("deflate-raw")),UNZIP);
 if(out.length!==expanded||crc32(out)!==crc)throw Error("zip_integrity");return out;
}
const stamp=(s:string)=>/^\d{14}$/.test(s)?s.slice(0,4)+"-"+s.slice(4,6)+"-"+s.slice(6,8)+"T"+s.slice(8,10)+":"+s.slice(10,12)+":"+s.slice(12,14)+"Z":null;
const relevant=/(?:^|;)(?:ECON_[A-Z0-9_]*(?:BANK|INFLATION|INTEREST|CURRENCY|STOCK|TRADE|DEBT|MARKET|MONETARY|OIL|GOLD|COMMODIT|FINANC|GDP)[A-Z0-9_]*|WB_[A-Z0-9_]*(?:MONETARY_POLICY|CENTRAL_BANK|FINANCIAL_MARKET|EXCHANGE_RATE|INFLATION|CAPITAL_MARKET|BANKING|FINANCIAL_SECTOR)[A-Z0-9_]*)(?:;|$)/;
Deno.serve(async(req)=>{
 if(req.method!=="POST")return response(405,{status:"method"});
 let token:string;try{token=JSON.parse(DEC.decode(await read(req.body,1024))).token;if(typeof token!=="string"||!/^[a-f0-9]{64}$/.test(token))throw Error("auth");}catch{return response(403,{status:"unauthorized"});}
 let job:any;try{job=await rpc("news_gkg_claim",{p_token:token});}catch{return response(403,{status:"unauthorized_or_unavailable"});}
 if(!job)return response(200,{status:"not_due"});
 let file:string|null=null,scanned=0,matched=0,bytes=0,status="retry",retry=0;const rows:any[]=[];
 async function download(url:string,max:number){const r=await fetch(url,{redirect:"manual",signal:AbortSignal.timeout(12000),headers:{"User-Agent":"FXBrokerUpdatesBot/2.0 (+https://www.forexbrokerupdates.com/about/)"}});if(r.status!==200){const h=r.headers.get("retry-after");if(h){const n=/^\d+$/.test(h)?Number(h):Math.ceil((Date.parse(h)-Date.now())/1000);if(Number.isFinite(n))retry=Math.min(2147483647,Math.max(0,n));}if([401,403].includes(r.status))status="restricted";await r.body?.cancel();throw Error("http");}if(Number(r.headers.get("content-length")||0)>max){await r.body?.cancel();throw Error("size");}return await read(r.body,max);}
 try{
 const index=DEC.decode(await download(HOST+"/gdeltv2/lastupdate.txt",8192));
 const line=index.split(/\r?\n/).map(x=>/^(\d+) ([a-f0-9]{32}) https?:\/\/data\.gdeltproject\.org\/gdeltv2\/(\d{14})\.gkg\.csv\.zip$/.exec(x.trim())).find(Boolean);
 if(!line)throw Error("index");
 const latest=line[3],date=stamp(latest);if(!date||!Number.isFinite(Date.parse(date))||Math.abs(Date.now()-Date.parse(date))>86400000)throw Error("date");
 const latestMs=Date.parse(date),previous=job.last_file?stamp(job.last_file):null;
 if(job.last_file&&(!previous||!Number.isFinite(Date.parse(previous))))throw Error("cursor");
 const previousMs=previous?Date.parse(previous):null;
 if(previousMs!==null&&(latestMs-previousMs)>7*86400000){status="catchup_window_exceeded";throw Error("catchup_window_exceeded");}
 if(previousMs!==null&&previousMs>=latestMs){file=job.last_file;status="unchanged";}else{
 const target=previousMs===null?latestMs:previousMs+900000;
 if(target>latestMs||target%900000!==0)throw Error("cursor_alignment");
 file=new Date(target).toISOString().replace(/[-:T]/g,"").slice(0,14);
 const size=file===latest?Number(line[1]):null;if(size!==null&&(size<1||size>MAX))throw Error("size");
 const raw=await download(HOST+"/gdeltv2/"+file+".gkg.csv.zip",MAX);bytes=raw.length;if(size!==null&&bytes!==size)throw Error("length");
 const csv=DEC.decode(await unzip(raw,file));
 for(const line of csv.split("\n")){if(!line.trim())continue;scanned++;if(scanned>50000)throw Error("row_limit");const f=line.split("\t",9);if(f.length<9||f[2]!=="1"||!relevant.test(f[7]))continue;matched++;
 if(rows.length>=1000)continue;
 try{const u=new URL(f[4]);if(!["http:","https:"].includes(u.protocol)||u.username||u.password||u.port||!/[a-z]{2,}$/i.test(u.hostname))continue;u.hash="";for(const k of [...u.searchParams.keys()])if(/^utm_|^(fbclid|gclid)$/i.test(k))u.searchParams.delete(k);const t=stamp(f[1]);if(!t||u.href.length>2048)continue;rows.push({url:u.href,domain:u.hostname.toLowerCase().replace(/^www\./,""),seen_at:t});}catch{continue;}
 }
 status="ok";}
 }catch{if(!["restricted","catchup_window_exceeded"].includes(status))status="retry";}
 try{return response(200,await rpc("news_gkg_finish",{p_lease:job.lease,p_file:file,p_status:status,p_scanned:scanned,p_matched:matched,p_bytes:bytes,p_rows:status==="ok"?rows:[],p_retry:retry}));}catch{return response(503,{status:"finish_failed"});}
});
