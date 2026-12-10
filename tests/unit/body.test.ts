import {describe,it,expect} from "vitest";
import {z} from "zod";
import {parseBoundedBody} from "@/lib/security/body";
const schema=z.object({note:z.string()});
function req(body:string,headers?:HeadersInit){return new Request("http://localhost/test",{method:"POST",body,headers});}
describe("bounded JSON body",()=>{
 it("validates exact UTF-8 byte length including multibyte values",async()=>{
  const text=JSON.stringify({note:"é漢"}),n=new TextEncoder().encode(text).length;
  expect(await parseBoundedBody(req(text),schema,n)).toEqual({data:{note:"é漢"}});
  expect(await parseBoundedBody(req(text),schema,n-1)).toEqual({error:"Payload too large"});
 });
 it("does not trust a false small content-length",async()=>{
  expect(await parseBoundedBody(req(JSON.stringify({note:"123456789"}),{"content-length":"1"}),schema,8)).toEqual({error:"Payload too large"});
 });
 it("rejects oversized announced body before reading",async()=>{
  expect(await parseBoundedBody(req("{}",{"content-length":"100"}),schema,10)).toEqual({error:"Payload too large"});
 });
 it("rejects malformed JSON and invalid schema",async()=>{
  expect(await parseBoundedBody(req("{"),schema,100)).toEqual({error:"Invalid JSON"});
  expect((await parseBoundedBody(req("{}"),schema,100)).error).toBeTruthy();
 });
 it("rejects a multichunk stream over the cap",async()=>{
  const encoder=new TextEncoder();
  const stream=new ReadableStream<Uint8Array>({start(c){c.enqueue(encoder.encode('{"note":"'));c.enqueue(encoder.encode('1234567890'));c.enqueue(encoder.encode('"}'));c.close();}});
  const r=new Request("http://localhost/test",{method:"POST",body:stream,duplex:"half"} as RequestInit&{duplex:"half"});
  expect(await parseBoundedBody(r,schema,12)).toEqual({error:"Payload too large"});
 });
});
