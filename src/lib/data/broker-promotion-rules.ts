export type PromotionEvidence = {
  status?: string;
  is_verified: boolean;
  starts_at: string | null;
  ends_at: string | null;
  source_url: string | null;
  terms_url: string | null;
  legal_entity?: string | null;
  eligible_regions?: string | null;
  public_listing_permitted?: boolean;
  checked_at?: string | null;
};

export function isHttpsEvidence(url: string | null): boolean {
  if (!url) return false;
  try {
    const parsed = new URL(url);
    const host=parsed.hostname.toLowerCase().replace(/\.$/,"");
    return parsed.protocol === "https:" && !!host && !parsed.username && !parsed.password
      && !/(^|\.)(example\.com|example\.net|example\.org|invalid|test|localhost|local)$/.test(host)
      && !/^[\d.]+$/.test(host) && !host.startsWith("[");
  } catch { return false; }
}

/** Only explicitly verified, dated offers with both evidence and terms are
 * eligible for the current-offers display. Missing expiry is not perpetual. */
export function hasPromotionEvidence(p: PromotionEvidence, now = Date.now()): boolean {
  if(p.public_listing_permitted!==true||!p.legal_entity?.trim()||!p.eligible_regions?.trim()||!p.checked_at)return false;
  const checked=Date.parse(p.checked_at);
  if(!Number.isFinite(checked)||checked>now)return false;
  if (!p.is_verified || !isHttpsEvidence(p.source_url) || !isHttpsEvidence(p.terms_url)) return false;
  if (!p.starts_at || !p.ends_at) return false;
  const starts = Date.parse(p.starts_at), ends = Date.parse(p.ends_at);
  return Number.isFinite(starts) && Number.isFinite(ends) && starts<ends;
}
export function isCurrentPromotion(p: PromotionEvidence, now = Date.now()): boolean {
  if (p.status !== undefined && p.status !== "active") return false;
  if(!hasPromotionEvidence(p,now))return false;
  return Date.parse(p.starts_at!)<=now && now<Date.parse(p.ends_at!);
}
