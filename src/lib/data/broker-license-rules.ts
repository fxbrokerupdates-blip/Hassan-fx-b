import { isPublicOfferEvidence } from "./broker-promotion-rules";

export type LicenseEvidence = {
  status: string;
  regulator: string;
  legal_entity?: string | null;
  license_number: string | null;
  jurisdiction: string | null;
  verification_url: string | null;
  verified_at: string | null;
  observed_disposition?: string | null;
  disposition_observed_on?: string | null;
  disposition_effective_on?: string | null;
  disposition_evidence_kind?: string | null;
  disposition_source?: string | null;
  disposition_summary?: string | null;
};

/** A recorded evidence check, never proof of current authorization.
 * Require an identifiable record, non-placeholder HTTPS source, and valid past check date. */
export function hasRecordedLicenseCheck(r: LicenseEvidence, now = Date.now()): boolean {
  if (r.observed_disposition && !["active","unverified"].includes(r.observed_disposition)) return false;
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

export function recordedDisposition(r:LicenseEvidence){
 const labels:Record<string,string>={active:"Recorded active observation",restricted:"Restricted activity recorded",suspended:"Suspension recorded",withdrawn:"Withdrawal recorded",revoked:"Revocation recorded",expired:"Expiry recorded",renunciation_review:"Voluntary renunciation under examination",unverified:"Authorization unverified"};
 const label=r.observed_disposition?labels[r.observed_disposition]:null;
 if(!label||!r.disposition_observed_on||!r.disposition_summary||!isPublicOfferEvidence(r.disposition_source??null))return null;
 return {label,summary:r.disposition_summary,observed:r.disposition_observed_on,effective:r.disposition_effective_on??null,quality:r.disposition_evidence_kind?.startsWith("indexed")?"Indexed official source; current status requires direct recheck":"Official source observation; recheck current status",source:r.disposition_source!};
}
