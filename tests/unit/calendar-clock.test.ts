import {it,expect} from "vitest";
import {clockAnchor} from "../../src/lib/data/calendar-clock";
it("uses the request midpoint and rejects unreliable synchronization",()=>{
 expect(clockAnchor(100000,20,100)).toEqual({serverMs:100040,monoMs:100});
 expect(clockAnchor(100000,20,2021)).toBeNull();
 expect(clockAnchor(100000,20,19)).toBeNull();
 expect(clockAnchor(NaN,20,100)).toBeNull();
});
