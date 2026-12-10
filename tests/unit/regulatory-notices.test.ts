import {describe,it,expect} from "vitest";
import {regulatorForNotice,sameRegulatorHost,requiresRegulatorReview,isDatedNotice} from "../../src/lib/news/regulatory-notices";
const fixture="https://www.fca.org.uk/news/warnings/fixture-only";
describe("regulator warning provenance",()=>{
  it("recognizes only official warning paths",()=>{
    expect(regulatorForNotice(fixture)).toBe("FCA");
    expect(regulatorForNotice("https://www.sc.com.my/resources/media/investor-alert-updates/fixture-only")).toBe("Securities Commission Malaysia");
    for(const u of ["https://fca.org.uk.attacker.invalid/news/warnings/fixture","https://www.fca.org.uk/news/warnings/","https://www.fca.org.uk/news/warnings/rss.xml","https://www.fca.org.uk/news/other","http://www.fca.org.uk/news/warnings/fixture","https://user@www.fca.org.uk/news/warnings/fixture"]) expect(regulatorForNotice(u)).toBeNull();
  });
  it("requires same official host and mandatory editorial review",()=>{
    expect(sameRegulatorHost("https://www.fca.org.uk/news/warnings/rss.xml",fixture)).toBe(true);
    expect(sameRegulatorHost("https://attacker.invalid/rss",fixture)).toBe(false);
    expect(requiresRegulatorReview("regulator")).toBe(true);
    expect(requiresRegulatorReview("financial_rss")).toBe(false);
  });
  it("rejects undated, invalid and future notices",()=>{
    const now=Date.parse("2026-12-01T00:00:00Z");
    expect(isDatedNotice("2026-11-30T00:00:00Z",now)).toBe(true);
    for(const d of [null,"invalid","2026-12-02T00:00:00Z"]) expect(isDatedNotice(d,now)).toBe(false);
  });
});
