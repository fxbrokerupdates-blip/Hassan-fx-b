import {describe,it,expect} from "vitest";import {sourceBatchLimit} from "@/lib/jobs/budget";
describe("source worker request budget",()=>{it("bounds due source claims by configured cap and fetch budget",()=>{expect(sourceBatchLimit(50,30000)).toBe(3);expect(sourceBatchLimit(15,10000)).toBe(8);expect(sourceBatchLimit(2,10000)).toBe(2);expect(sourceBatchLimit(0,NaN)).toBe(1);});});
