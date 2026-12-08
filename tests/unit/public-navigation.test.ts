import {describe,it,expect} from "vitest";
import {activeNavigationGroup,activeNavigationHref,buildPublicNavigation,primaryNavigation} from "@/lib/public-navigation";
import type {NavItem} from "@/types/db";
describe("public V3 navigation",()=>{
 it("uses the seven canonical primary routes while IB is deferred",()=>expect(primaryNavigation().map(g=>g.href)).toEqual(["/","/brokers","/market-quotes","/news","/economic-calendar","/trading-calculators","/dashboard"]));
 it("resolves conflicting and nested routes exactly once",()=>{
  const g=primaryNavigation();
  for(const [route,key] of [["/broker-updates","news"],["/brokers/example","brokers"],["/compare-brokers","brokers"],["/market-intelligence","markets"],["/category/scam-alerts","news"],["/free-tools/banner-prompts","tools"],["/dashboard/trader","workspace"],["/dashboard/broker-directory","workspace"],["/economic-calendar","calendar"],["/","home"]]) expect(activeNavigationGroup(route,g)).toBe(key);
  expect(activeNavigationGroup("/brokers-other",g)).toBeUndefined();
  expect(activeNavigationHref("/dashboard/trader",g.find(x=>x.key==="workspace")!.links)).toBe("/dashboard/trader");
 });
 it("preserves CMS filtered destinations, deduplicates and rejects prohibited or disabled links",()=>{
  const n=(id:string,href:string,label:string,parent_id:string|null=null):NavItem=>({id,href,label,parent_id,sort_order:1,is_visible:true});
  const {groups,more}=buildPublicNavigation([n("a","/broker-updates","Broker Updates"),n("b","/category/scam-alerts","Scam alerts","a"),n("c","/trading-updates?market=gold","Gold"),n("d","/about","About"),n("e","https://dottplus.com","Dott Plus"),n("f","/free-tools/banner-prompts","Disabled"),n("g","javascript:alert(1)","Bad"),n("h","/ib-directory?region=all","IB directory"),n("i","/ib-programs","IB Network")],{banner_prompts:false});
  const all=[...groups.flatMap(g=>[g,...g.links]),...more].map(x=>x.href);
  expect(new Set(all).size).toBe(all.length);
  expect(all).toContain("/category/scam-alerts");expect(all).toContain("/trading-updates?market=gold");expect(all).toContain("/about");expect(all).not.toContain("/free-tools/banner-prompts");expect(all).not.toContain("https://dottplus.com");expect(all).not.toContain("javascript:alert(1)");expect(all).not.toContain("/ib-directory?region=all");expect(all).not.toContain("/ib-programs");
 });
});
