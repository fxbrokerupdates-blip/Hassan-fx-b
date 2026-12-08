import {describe,it,expect} from "vitest";
import {activeSidebarHref,groupMemberItems,groupSidebarItems} from "@/lib/sidebar-navigation";
const item=(href:string,group?:string)=>({href,label:href,icon:"file",group});
describe("shared sidebar navigation",()=>{
 it("preserves permission-filtered member inventory and never restores hidden optional items",()=>{
  const items=[item("/dashboard"),item("/dashboard/news?type=broker"),item("/dashboard/news?type=all"),item("/dashboard/brokers"),item("/dashboard/settings")];
  const grouped=groupMemberItems(items,[item("/dashboard/studio"),{...item("/dashboard/brokers"),label:"Favourite Brokers"}]);
  expect(new Set(grouped.map(x=>x.href))).toEqual(new Set(items.map(x=>x.href)));
  expect(grouped.find(x=>x.href==="/dashboard/brokers")?.label).toBe("Favourite Brokers");
  expect(groupSidebarItems(grouped).map(([name])=>name)).toEqual(["Workspace","Brokers & IB","News & content","Account"]);
 });
 it("resolves member and admin exact nested and query-aware active routes",()=>{
  const items=["/admin","/admin/users","/admin/r/news?news_type=broker","/admin/r/news?news_type=trading","/admin/r/brokers"].map(x=>item(x));
  expect(activeSidebarHref("/admin/users/example",new URLSearchParams(),items)).toBe("/admin/users");
  expect(activeSidebarHref("/admin/r/news",new URLSearchParams("news_type=trading"),items)).toBe("/admin/r/news?news_type=trading");
  expect(activeSidebarHref("/admin/r/brokers-extra",new URLSearchParams(),items)).toBeUndefined();
  expect(activeSidebarHref("/dashboard/news",new URLSearchParams("type=broker"),[item("/dashboard/news?type=all"),item("/dashboard/news?type=broker")])).toBe("/dashboard/news?type=broker");
 });
});
