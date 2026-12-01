import { isHttpsEvidence } from "./broker-promotion-rules";

export type LicenseEvidence = {
  status: string;
  regulator: string;
  license_number: string | null;
  jurisdiction: string | null;
  verification_url: string | null;
  verified_at: string | null;
};

/** A recorded evidence check, never proof of current authorization.
 * Require an identifiable record, non-placeholder HTTPS source, and valid past check date. */
export function hasRecordedLicenseCheck(r: LicenseEvidence, now = Date.now()): boolean {
  if (r.status !== "verified" || !r.regulator.trim() || !r.license_number?.trim() || !r.jurisdiction?.trim() || !isHttpsEvidence(r.verification_url) || !r.verified_at) return false;
  const host = new URL(r.verification_url!).hostname.toLowerCase();
  if (host === "localhost" || /(^|\.)(example\.com|example\.net|example\.org|invalid|test|localhost)$/.test(host)) return false;
  const checked = Date.parse(r.verified_at);
  return Number.isFinite(checked) && checked <= now;
}

export function recordedLicenseStatus(r: LicenseEvidence, now = Date.now()): string {
  if (hasRecordedLicenseCheck(r, now)) return "Recorded checked";
  if (r.status === "verified") return "Evidence incomplete";
  if (r.status === "expired") return "Recorded expired";
  if (r.status === "revoked") return "Recorded revoked";
  return "Not independently checked";
}
