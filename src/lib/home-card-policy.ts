/** Shared card validation and fail-closed presentation. */
const legacy = new Set(["https://www.facebook.com/","https://www.linkedin.com/","https://example.com/dott-plus"]);
const partnerKeys = ["facebook","dott_plus","linkedin"];
const creatorPaths: Record<string,string> = {banner:"/free-tools/banner-prompts",video:"/free-tools/video-scripts"};
export function safePartnerDestination(value: unknown, isolated = process.env.FX_ISOLATED_STACK === "1" && process.env.NEXT_PUBLIC_SUPABASE_URL === "http://localhost:54321"): boolean {
  if(typeof value !== "string" || !value || /[\s\\]/.test(value) || !/^https:\/\//i.test(value)) return false;
  try {
    const u = new URL(value);
    if(u.protocol !== "https:" || u.username || u.password || u.port || !u.hostname.includes(".")) return false;
    const h = u.hostname.toLowerCase().replace(/\.$/,"");
    if(isolated && h === "phase1.test.invalid") return true;
    if(/(?:^|\.)(?:example\.(?:com|net|org)|localhost|invalid|test|local)$/.test(h)) return false;
    if(/^(?:www\.)?(?:facebook\.com|linkedin\.com)$/.test(h) && u.pathname.replace(/\/+$/,"")==="") return false;
    return true;
  } catch { return false; }
}
export function safeCardImage(value: unknown, storageUrl = process.env.NEXT_PUBLIC_SUPABASE_URL): boolean {
  if(typeof value !== "string" || !value || /[\s\\]/.test(value)) return false;
  if(/^\/images\/[a-zA-Z0-9/_\-.]+$/.test(value) && !value.split("/").includes("..")) return true;
  try {
    const u = new URL(value), storage = new URL(storageUrl || "");
    return u.protocol==="https:" && !u.username && !u.password && u.origin===storage.origin && u.pathname.startsWith("/storage/v1/object/public/") && !u.hash;
  } catch { return false; }
}
export function validateHomepageCards(section: string, content: unknown): string | null {
  if(section!=="social_cards" && section!=="daily_tools") return null;
  const partner = section==="social_cards", keys=partner?partnerKeys:Object.keys(creatorPaths);
  const cards=(content as {cards?:unknown})?.cards;
  if(!Array.isArray(cards) || cards.length>keys.length) return "Invalid card list.";
  const seen=new Set<string>();
  for(const raw of cards){
    if(!raw || typeof raw!=="object" || Array.isArray(raw)) return "Invalid card.";
    const c=raw as Record<string,unknown>;
    if(typeof c.key!=="string" || !keys.includes(c.key) || seen.has(c.key)) return "Invalid or duplicate card key.";
    seen.add(c.key);
    for(const field of partner?["title","description"]:["title_line1","title_line2","description"]){
      if(typeof c[field]!=="string" || !(c[field] as string).trim() || (c[field] as string).length>500) return "Invalid card "+field+".";
    }
    if(c.visible!==undefined && typeof c.visible!=="boolean") return "Card visibility must be a toggle.";
    if(c.cta_label!==undefined && (typeof c.cta_label!=="string" || c.cta_label.length>60)) return "CTA label must be at most 60 characters.";
    if(c.image_url!==undefined && c.image_url!=="" && !safeCardImage(c.image_url)) return "Use a local /images/ asset or the configured public media storage HTTPS URL.";
    if(partner){
      if(typeof c.href!=="string" || (c.href!=="" && !legacy.has(c.href) && !safePartnerDestination(c.href))) return "Use a valid non-placeholder HTTPS destination without embedded credentials, or leave it blank.";
      if(c.external!==undefined && typeof c.external!=="boolean") return "Invalid external-link setting.";
    } else if(c.href!==creatorPaths[c.key]) return "Creator cards must link to their assigned library.";
  }
  return null;
}
