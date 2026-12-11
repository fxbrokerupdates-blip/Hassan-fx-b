import {describe,it,expect} from "vitest";
import {RESOURCES} from "@/lib/admin/resources";
import {buildRecord} from "@/lib/admin/validate";
describe("Broker CMS form constraints",()=>{
 it("builds an actual database-compatible new broker record",()=>{
  const fd=new FormData();fd.set("name","Admin Broker Lifecycle Fixture");fd.set("status","active");
  const r=buildRecord(RESOURCES.brokers,fd,true);
  expect(r.errors).toEqual({});expect(r.values.slug).toBe("admin-broker-lifecycle-fixture");expect(r.values.status).toBe("active");expect(r.values.social_links).toEqual({});expect(r.values.countries_served).toEqual([]);
 });
 it("limits automatically generated broker slugs to database maximum",()=>{
  const fd=new FormData();fd.set("name","Broker "+ "long ".repeat(30));
  const r=buildRecord(RESOURCES.brokers,fd,true);expect(r.errors).toEqual({});expect(String(r.values.slug).length).toBeLessThanOrEqual(80);
 });
});
