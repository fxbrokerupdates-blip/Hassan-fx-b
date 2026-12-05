import {describe,it,expect} from "vitest";
import {collectSitemapRows} from "@/lib/sitemap-pagination";
describe("public sitemap keyset pagination",()=>{
 it("continues after short capped pages and retrieves each identity once",async()=>{
  const rows=Array.from({length:1101},(_,i)=>({slug:String(i).padStart(5,"0")}));
  const cursors:(string|null)[]=[];
  const got=await collectSitemapRows(async(after,limit)=>{
   cursors.push(after);
   return {data:rows.filter(x=>after===null||x.slug>after).slice(0,Math.min(200,limit)),error:null};
  });
  expect(got).toEqual(rows);expect(cursors).toEqual([null,"00199","00399","00599","00799","00999","01100"]);
 });
 it("fails closed on duplicate cursor, server error, overflow or exhausted page bound",async()=>{
  await expect(collectSitemapRows(async()=>({data:[{slug:"same"}],error:null}))).rejects.toThrow("cursor");
  await expect(collectSitemapRows(async()=>({data:null,error:{code:"timeout"}}))).rejects.toThrow("unavailable");
  await expect(collectSitemapRows(async()=>({data:[{slug:"a"},{slug:"b"}],error:null}),1)).rejects.toThrow("partitioning");
  await expect(collectSitemapRows(async()=>({data:[{slug:"a"}],error:null}),10,1)).rejects.toThrow("pagination limit");
 });
});
