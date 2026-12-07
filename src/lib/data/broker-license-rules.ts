import { isPublicOfferEvidence } from "./broker-promotion-rules";

export type LicenseEvidence = {
  status: string;
  regulator: string;
  legal_entity?: string | null;
  license_number: string | null;
  jurisdiction: string | null;
  verification_url: string | null;
  verified_at: string | null;
};

/** A recorded evidence check, never proof of current authorization.
 * Require an identifiable record, non-placeholder HTTPS source, and valid past check date. */
export function hasRecordedLicenseCheck(r: LicenseEvidence, now = Date.now()): boolean {
  if (r.status !== "verified" || !r.regulator?.trim() || !r.legal_entity?.trim() || !r.license_number?.trim() || !r.jurisdiction?.trim() || !isPublicOfferEvidence(r.verification_url) || !r.verified_at) return false;
  const checked = Date.parse(r.verified_at);
  return Number.isFinite(checked) && checked <= now && now - checked <= 90 * 86400000;
}

export function recordedLicenseStatus(r: LicenseEvidence, now = Date.now()): string {
  if (hasRecordedLicenseCheck(r, now)) return "Recorded checked";
  if (r.status === "verified" && r.verified_at && Number.isFinite(Date.parse(r.verified_at)) && now - Date.parse(r.verified_at) > 90 * 86400000) return "Historical check — recheck required";
  if (r.status === "verified") return "Evidence incomplete";
  if (r.status === "expired") return "Recorded expired";
  if (r.status === "withdrawn") return "Recorded withdrawn — not active";
  if (r.status === "revoked") return "Recorded revoked";
  return "Not independently checked";
}
