import { describe, expect, it } from "vitest";
import { activeMemberHref } from "@/lib/member-navigation";
const items = ["/dashboard","/dashboard/brokers","/dashboard/broker-directory","/dashboard/news?type=all","/dashboard/news?type=broker","/dashboard/news?type=trading"].map(href=>({href}));
describe("member navigation",()=>{
 it("distinguishes broker directory and favourites",()=>{
  expect(activeMemberHref("/dashboard/broker-directory",new URLSearchParams("q=gold"),items)).toBe("/dashboard/broker-directory");
  expect(activeMemberHref("/dashboard/brokers",new URLSearchParams(),items)).toBe("/dashboard/brokers");
 });
 it("matches exact news subtype, default all, and desktop aggregate",()=>{
  expect(activeMemberHref("/dashboard/news",new URLSearchParams("type=broker&q=gold"),items)).toBe("/dashboard/news?type=broker");
  expect(activeMemberHref("/dashboard/news",new URLSearchParams(),items)).toBe("/dashboard/news?type=all");
  expect(activeMemberHref("/dashboard/news",new URLSearchParams("type=trading"),items.slice(0,4))).toBe("/dashboard/news?type=all");
 });
 it("does not treat similar prefixes as active",()=>{
  expect(activeMemberHref("/dashboard/brokers-extra",new URLSearchParams(),items)).toBeUndefined();
  expect(activeMemberHref("/dashboard",new URLSearchParams(),items)).toBe("/dashboard");
 });
});
