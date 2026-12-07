import { describe, expect, it } from "vitest";
import { hasRecordedLicenseCheck, recordedLicenseStatus, recordedDisposition } from "../../src/lib/data/broker-license-rules";

const now = Date.parse("2026-11-25T12:00:00Z");
// Synthetic test case; not a claim that any actual broker has a licence.
const valid = { status: "verified", regulator: "Fixture regulator", legal_entity: "Fixture legal entity", jurisdiction: "Fixture jurisdiction", license_number: "fixture-123", verification_url: "https://www.fca.org.uk/consumers/how-check-firm-individual-authorised", verified_at: "2026-11-24T00:00:00Z" };
describe("recorded license evidence", () => {
  it("accepts a complete recorded check without claiming current authorization", () => {
    expect(hasRecordedLicenseCheck(valid, now)).toBe(true);
    expect(recordedLicenseStatus(valid, now)).toBe("Recorded checked");
  });
  it("rejects missing legal record fields and dates", () => {
    for (const changes of [{regulator:" "},{legal_entity:null},{legal_entity:" "},{license_number:null},{jurisdiction:" "},{verified_at:null},{verified_at:"invalid"},{verified_at:"2026-11-26T00:00:00Z"}]) {
      expect(hasRecordedLicenseCheck({...valid,...changes},now)).toBe(false);
      expect(recordedLicenseStatus({...valid,...changes},now)).toBe("Evidence incomplete");
    }
  });
  it("rejects unsafe and placeholder evidence", () => {
    for (const url of [null,"http://www.fca.org.uk/","javascript:alert(1)","https://user:pass@www.fca.org.uk/","https://example.com/licence","https://fixture.test.invalid/","https://localhost/","https://foo.internal/register","https://example.org./","https://register.example.net/","https://www.fca.org.uk:444/","https://www.fca.org.uk\\fake"]) expect(hasRecordedLicenseCheck({...valid,verification_url:url},now)).toBe(false);
  });
  it("preserves explicit historical revoked and expired states", () => {
    for (const status of ["revoked","expired","unverified"]) expect(hasRecordedLicenseCheck({...valid,status},now)).toBe(false);
    expect(recordedLicenseStatus({...valid,status:"revoked"},now)).toBe("Recorded revoked");
    expect(recordedLicenseStatus({...valid,status:"expired"},now)).toBe("Recorded expired");
  });
});

it("never treats a pre-migration legacy verified record without an entity as checked",()=>{
 const legacy={status:"verified",regulator:"FCA",license_number:"123456",jurisdiction:"GB",verification_url:"https://register.fca.org.uk/",verified_at:"2026-11-25T00:00:00Z"};
 expect(hasRecordedLicenseCheck(legacy,Date.parse("2026-12-02T00:00:00Z"))).toBe(false);
});

it("expires the recorded-check indicator after 90 days without erasing historical evidence",()=>{
 const checked=Date.parse(valid.verified_at);
 expect(hasRecordedLicenseCheck(valid,checked+90*86400000)).toBe(true);
 expect(hasRecordedLicenseCheck(valid,checked+90*86400000+1)).toBe(false);
 expect(recordedLicenseStatus(valid,checked+91*86400000)).toBe("Historical check — recheck required");
});

it("treats withdrawal as a distinct non-active disposition",()=>{expect(hasRecordedLicenseCheck({...valid,status:"withdrawn"},now)).toBe(false);expect(recordedLicenseStatus({...valid,status:"withdrawn"},now)).toBe("Recorded withdrawn — not active");});

it("withholds a checked badge on all adverse observations even if a stale verified flag persists",()=>{for(const observed_disposition of ["restricted","suspended","withdrawn","revoked","expired","renunciation_review"])expect(hasRecordedLicenseCheck({...valid,observed_disposition},now)).toBe(false);});
it("keeps indexed source quality distinct from final authorization",()=>{const r={...valid,status:"unverified",observed_disposition:"renunciation_review",disposition_observed_on:"2026-11-25",disposition_evidence_kind:"indexed_register",disposition_source:valid.verification_url,disposition_summary:"Review pending"};expect(recordedDisposition(r)?.quality).toContain("direct recheck");expect(hasRecordedLicenseCheck(r,now)).toBe(false);expect(recordedDisposition({...r,disposition_source:"javascript:alert(1)"})).toBeNull();});
