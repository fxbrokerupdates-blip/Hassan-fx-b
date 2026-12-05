import { createSupabasePublic } from "@/lib/supabase/server";
import { absoluteUrl } from "@/lib/utils";
import {env} from "@/lib/env";
import {xmlEscape as esc,isSelfCanonical} from "@/lib/seo-rules";
import {collectSitemapRows} from "@/lib/sitemap-pagination";

export const revalidate = 300;


/** Google News sitemap — articles published in the last 48 hours. */
export async function GET() {
  const db = createSupabasePublic();
  const now=Date.now();
  const since=new Date(now-48*3600_000).toISOString(),until=new Date(now).toISOString();
  type Article={slug:string;title:string;published_at:string;canonical_url:string|null};
  let articles:Article[]=[];
  try {
    if(db)articles=await collectSitemapRows<Article>((after,limit)=>{
      let q=db.from("news_articles").select("slug,title,published_at,canonical_url").eq("status","published").eq("is_sample",false).eq("noindex",false).gte("published_at",since).lte("published_at",until).order("slug",{ascending:true}).limit(limit);
      if(after!==null)q=q.gt("slug",after);
      return q;
    });
  } catch {
    return new Response("News sitemap temporarily unavailable",{status:503,headers:{"Cache-Control":"no-store"}});
  }
  // Apply the 1000-entry protocol limit after canonical eligibility, not before it.
  const items=articles.filter(a=>isSelfCanonical(a.canonical_url,`/news/${a.slug}`,env.siteUrl))
    .sort((a,b)=>Date.parse(b.published_at)-Date.parse(a.published_at)||(a.slug<b.slug?-1:a.slug>b.slug?1:0))
    .slice(0,1000)
    .map(a=>`<url><loc>${esc(absoluteUrl(`/news/${a.slug}`))}</loc><news:news><news:publication><news:name>FX Broker Updates</news:name><news:language>en</news:language></news:publication><news:publication_date>${esc(a.published_at)}</news:publication_date><news:title>${esc(a.title)}</news:title></news:news></url>`).join("");
  const xml = `<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:news="http://www.google.com/schemas/sitemap-news/0.9">${items}</urlset>`;
  return new Response(xml, { headers: { "Content-Type": "application/xml; charset=utf-8" } });
}
