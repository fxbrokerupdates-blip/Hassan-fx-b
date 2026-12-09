// Source discovery uses the publisher's documented public data API.
const origin="https://data.snb.ch/api/cube/snbgwdzid";
const response=await fetch(origin+"/dimensions/en",{signal:AbortSignal.timeout(15000),headers:{Accept:"application/json"},redirect:"error"});
if(!response.ok)throw Error("SNB dimension HTTP "+response.status);
const metadata=await response.text();
if(metadata.length>500000)throw Error("Unexpected dimension payload size");
console.log("SNB_DIMENSIONS",JSON.stringify(JSON.parse(metadata)).slice(0,12000));
const csv=await fetch(origin+"/data/csv/en",{signal:AbortSignal.timeout(15000),headers:{Accept:"text/csv"},redirect:"error"});
if(!csv.ok)throw Error("SNB CSV HTTP "+csv.status);
const reader=csv.body?.getReader();if(!reader)throw Error("No CSV body");
const decoder=new TextDecoder();let prefix="";
try{
 while(prefix.length<8000){
  const {value,done}=await reader.read();if(done)break;
  prefix+=decoder.decode(value,{stream:true});
 }
}finally{await reader.cancel();}
console.log("SNB_SCHEMA",JSON.stringify(prefix.split(/\r?\n/).slice(0,12)));
