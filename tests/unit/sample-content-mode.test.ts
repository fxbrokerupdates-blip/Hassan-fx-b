import {describe,it,expect} from "vitest";
import {allowSampleContent} from "@/lib/env";
describe("fictional content only in explicit local development",()=>{
 it("allows local development",()=>expect(allowSampleContent("development",undefined,"development")).toBe(true));
 it("refuses hosted deployment, production build and unknown modes",()=>{
 for(const [app,vercel,node] of [["development","preview","development"],["development","production","development"],["development",undefined,"production"],["preview",undefined,"development"],["production",undefined,"development"],["unknown",undefined,undefined]])expect(allowSampleContent(app!,vercel,node)).toBe(false);
 });
});
