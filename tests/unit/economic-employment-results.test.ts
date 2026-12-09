import {it,expect} from "vitest";
import {employmentReleaseIdentity,mergeEmploymentResults,dueEmploymentRelease} from "../../src/lib/data/economic-employment-results";
import type {EconomicEvent} from "../../src/lib/data/economic-events";
const event:EconomicEvent={date:"2027-01-08",utc:"2027-01-08T13:30:00Z",currency:"USD",name:"Employment situation — December (NFP)",provider:"BLS",url:"https://www.bls.gov",impact:"High"};
const row={release_date:"2027-01-08",reference_period:"2026-12-01",scheduled_utc:event.utc!,observed_at:"2027-01-08T13:30:05Z",payrolls:123000,previous_payrolls:100000,revised_previous:99000,unemployment:4.2,source_url:"https://www.bls.gov/news.release/archives/empsit_01082027.htm"};
const now=new Date("2027-01-08T13:31:00Z");
it("matches exact cross-year event identity and official release evidence",()=>{
 expect(employmentReleaseIdentity(event)?.reference).toBe("2026-12");
 const rows=mergeEmploymentResults([event],[row],now);
 expect(rows[0].actual?.value).toBe("+123,000");expect(rows[0].revisedPrevious?.value).toBe("+99,000");expect(rows[1].actual?.value).toBe("4.2%");
});
it("rejects premature, mismatched and cancelled releases",()=>{
 for(const r of [{...row,observed_at:"2027-01-08T13:29:00Z"},{...row,reference_period:"2026-11-01"},{...row,source_url:"https://other.example"}])expect(mergeEmploymentResults([event],[r],now)[0].actual).toBeUndefined();
 expect(mergeEmploymentResults([{...event,cancelled:true}],[row],now)[0].actual).toBeUndefined();
});
it("keeps existing official results, but replaces attributed secondary estimates",()=>{
 const actual={value:"existing",source:event.url};
 expect(mergeEmploymentResults([{...event,actual}],[row],now)[0].actual).toEqual(actual);
 expect(mergeEmploymentResults([{...event,actual,actualSecondary:true}],[row],now)[0].actual?.value).toBe("+123,000");
});

it("requires fresh official collected identity and passed embargo before fetching",()=>{
 const collected={...event,reference:"2026-12"};
 expect(dueEmploymentRelease([collected],"2027-01-08T13:00:00Z",now)?.reference).toBe("2026-12");
 expect(dueEmploymentRelease([collected],"2027-01-06T13:00:00Z",now)).toBeNull();
 expect(dueEmploymentRelease([{...collected,reference:"2026-11"}],"2027-01-08T13:00:00Z",now)).toBeNull();
 expect(dueEmploymentRelease([collected,collected],"2027-01-08T13:00:00Z",now)).toBeNull();
 expect(dueEmploymentRelease([collected],"2027-01-08T12:00:00Z",new Date("2027-01-08T13:29:00Z"))).toBeNull();
});
