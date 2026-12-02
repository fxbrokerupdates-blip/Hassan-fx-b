import {describe,it,expect} from "vitest";
import {serverEnv} from "@/lib/server-env";
import {cronAuthorized} from "@/app/api/cron/auth";
import {sameOrigin} from "@/lib/security/http";
describe("scheduler authorization",()=>{
 it("rejects missing, incorrect and multibyte secrets without throwing",()=>{
  const old=serverEnv.cronSecret;serverEnv.cronSecret="fixture-secret-123456789";
  try{
   const check=(header:string)=>cronAuthorized(new Request("http://localhost/api/cron/run",{headers:{authorization:header}}));
   expect(check("Bearer "+serverEnv.cronSecret)).toBe(true);
   expect(check("Bearer "+serverEnv.cronSecret.slice(0,-1)+"é")).toBe(false);
   expect(check("Bearer incorrect")).toBe(false);
   expect(check("")).toBe(false);
  }finally{serverEnv.cronSecret=old;}
 });
});
describe("API origin enforcement",()=>{
 it("rejects protocol mismatch and untrusted forwarded host",()=>{
  const req=(origin:string,extra:HeadersInit={})=>new Request("https://example.invalid/api/saved",{headers:{origin,...extra}});
  expect(sameOrigin(req("https://example.invalid"))).toBe(true);
  expect(sameOrigin(req("http://example.invalid"))).toBe(false);
  expect(sameOrigin(req("https://foreign.invalid",{"x-forwarded-host":"foreign.invalid","x-forwarded-proto":"https"}))).toBe(false);
 });
});
