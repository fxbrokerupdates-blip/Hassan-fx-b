import type { ZodType } from "zod";

/** Bound actual incoming UTF-8 bytes before accumulating or decoding JSON.
 * Content-Length is an optimization only; absent or incorrect values never bypass the cap. */
export async function parseBoundedBody<T>(req:Request,schema:ZodType<T>,maxBytes=64_000):Promise<{data?:T;error?:string}> {
  const declared=req.headers.get("content-length");
  if(declared!==null){
    if(!/^\d+$/.test(declared))return {error:"Invalid Content-Length"};
    if(Number(declared)>maxBytes)return {error:"Payload too large"};
  }
  const reader=req.body?.getReader();
  let text="",total=0,raw:unknown;
  try{
    if(reader){
      const decoder=new TextDecoder("utf-8",{fatal:true});
      for(;;){
        const {done,value}=await reader.read();
        if(done)break;
        total+=value.byteLength;
        if(total>maxBytes){await reader.cancel().catch(()=>undefined);return {error:"Payload too large"};}
        text+=decoder.decode(value,{stream:true});
      }
      text+=decoder.decode();
    }
    raw=JSON.parse(text||"{}");
  }catch{return {error:"Invalid JSON"};}
  finally{reader?.releaseLock();}
  const parsed=schema.safeParse(raw);
  if(!parsed.success)return {error:parsed.error.issues[0]?.message??"Invalid input"};
  return {data:parsed.data};
}
