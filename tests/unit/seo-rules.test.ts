import {describe,it,expect} from "vitest";import {publicSeoUrl,isSelfCanonical,xmlEscape,allowIndexing} from "@/lib/seo-rules";
const site="https://fxbrokerupdates.com";
describe("SEO URL and indexing policy",()=>{
 it("keeps absolute external image and resolves local paths",()=>{expect(publicSeoUrl("https://cdn.example.org/a.png",site)).toBe("https://cdn.example.org/a.png");expect(publicSeoUrl("/images/logo.png",site)).toBe(site+"/images/logo.png");});
 it("rejects unsafe URLs and protocol-relative hosts",()=>{for(const v of ["javascript:alert(1)","//example.org/a","https://u:p@example.org","/\\example.org","/x\n"])expect(publicSeoUrl(v,site)).toBeUndefined();});
 it("only includes self-canonical records",()=>{expect(isSelfCanonical(null,"/news/item",site)).toBe(true);expect(isSelfCanonical(site+"/news/item","/news/item",site)).toBe(true);expect(isSelfCanonical("https://other.example/news/item","/news/item",site)).toBe(false);expect(isSelfCanonical("/news/other","/news/item",site)).toBe(false);});
 it("escapes sitemap titles and URL delimiters",()=>{expect(xmlEscape("A & B <C> \"D\" 'E'")).toBe("A &amp; B &lt;C&gt; &quot;D&quot; &apos;E&apos;");});
 it("never indexes preview and development",()=>{expect(allowIndexing("production","preview")).toBe(false);expect(allowIndexing("development","production")).toBe(false);expect(allowIndexing("production","production")).toBe(true);expect(allowIndexing("production")).toBe(true);});
});
