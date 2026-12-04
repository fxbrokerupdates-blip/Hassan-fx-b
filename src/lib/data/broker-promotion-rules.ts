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

/** Conservative public-offer URL contract, mirrored in the database read policy.
 * Only printable ASCII HTTPS URLs with a DNS hostname and no explicit port or credentials.
 * This validates syntax, not publisher identity or permission.
 */
export function isPublicOfferEvidence(url:string|null):boolean {
  if(!url||url.length>2048||/[^\x21-\x7e]/.test(url)||url.includes("\\"))return false;
  const match=/^https:\/\/([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*\.[a-z]{2,63})(?:[/?#][!-~]*)?$/i.exec(url);
  if(!match||match[1].length>253)return false;
  return !/(^|\.)(example\.com|example\.net|example\.org|invalid|test|localhost|local|internal|onion)$/i.test(match[1]);
}

/** Only explicitly verified, dated offers with both evidence and terms are
 * eligible for the current-offers display. Missing expiry is not perpetual. */
export function hasPromotionEvidence(p: PromotionEvidence, now = Date.now()): boolean {
  if(p.public_listing_permitted!==true||!p.legal_entity?.trim()||!p.eligible_regions?.trim()||p.legal_entity.length>250||p.eligible_regions.length>500||!p.checked_at)return false;
  const checked=Date.parse(p.checked_at);
  if(!Number.isFinite(checked)||checked>now)return false;
  if (!p.is_verified || !isPublicOfferEvidence(p.source_url) || !isPublicOfferEvidence(p.terms_url)) return false;
  if (!p.starts_at || !p.ends_at) return false;
  const starts = Date.parse(p.starts_at), ends = Date.parse(p.ends_at);
  return Number.isFinite(starts) && Number.isFinite(ends) && starts<ends;
}
export function isCurrentPromotion(p: PromotionEvidence, now = Date.now()): boolean {
  if (p.status !== undefined && p.status !== "active") return false;
  if(!hasPromotionEvidence(p,now))return false;
  return Date.parse(p.starts_at!)<=now && now<Date.parse(p.ends_at!);
}

/** Suppress duplicate current records for the same broker, entity, offer,
 * eligibility and campaign dates. Distinct jurisdictions are never merged. */
export function uniqueCurrentPromotions<T extends PromotionEvidence & {id:string;title:string;broker_id?:string}>(rows:T[],now=Date.now()):T[]{
 const distinct=new Map<string,T>();
 const norm=(v:string|null|undefined)=>(v??"").trim().replace(/\s+/g," ").toLowerCase();
 for(const row of rows){
  if(!isCurrentPromotion(row,now))continue;
  const key=JSON.stringify([row.broker_id??"",norm(row.legal_entity),norm(row.title),norm(row.eligible_regions),Date.parse(row.starts_at!),Date.parse(row.ends_at!)]);
  const existing=distinct.get(key);
  if(!existing||Date.parse(row.checked_at!)>Date.parse(existing.checked_at!)||(row.checked_at===existing.checked_at&&row.id<existing.id))distinct.set(key,row);
 }
 return [...distinct.values()];
}
