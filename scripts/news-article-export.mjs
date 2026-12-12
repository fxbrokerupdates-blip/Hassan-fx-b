// Deterministic export of approved public original reports.
import fs from 'node:fs';
import assert from 'node:assert/strict';
import path from 'node:path';
import {pathToFileURL} from 'node:url';
export function validArticle(a){
return /^official-[a-f0-9]{32}$/.test(a.slug)&&a.content_origin==="original"&&typeof a.noindex==="boolean"&&typeof a.title==="string"&&a.title.length>=8&&a.title.length<=300&&typeof a.summary==="string"&&a.summary.length>=20&&a.summary.length<=2000&&typeof a.content==="string"&&a.content.length>=200&&a.content.length<=12000&&typeof a.source_name==="string"&&a.source_name.length>0&&!/[<>]/.test(a.content)&&/^https:\/\/www\.(federalreserve\.gov|bankofcanada\.ca|rba\.gov\.au|bea\.gov|sec\.gov)\/[a-zA-Z0-9._~%\/-]+$/.test(a.original_url)&&[a.original_published_at,a.published_at,a.updated_at].every(x=>typeof x==="string"&&Number.isFinite(Date.parse(x)))&&Date.parse(a.original_published_at)<=Date.parse(a.published_at)&&Date.parse(a.published_at)<=Date.now()+300000;
}
export function renderArticle(a,all){
const esc=x=>String(x??"").replace(/[&<>"']/g,k=>({"&":"&amp;","<":"&lt;",">":"&gt;","\"":"&quot;","'":"&#39;"}[k]));
const url="https://www.forexbrokerupdates.com/news/"+a.slug+"/",title=a.title+" — FX Broker Updates";
const pub=new Date(a.published_at).toISOString(),mod=new Date(a.updated_at).toISOString(),orig=new Date(a.original_published_at).toISOString();
const json=JSON.stringify({"@context":"https://schema.org","@type":"NewsArticle",headline:a.title,description:a.summary,datePublished:pub,dateModified:mod,mainEntityOfPage:{"@type":"WebPage","@id":url},author:{"@type":"Organization",name:"FX Broker Updates",url:"https://www.forexbrokerupdates.com/"},publisher:{"@type":"Organization",name:"FX Broker Updates",url:"https://www.forexbrokerupdates.com/"},isBasedOn:a.original_url,inLanguage:"en"}).replace(/</g,"\\u003c");
const related=all.filter(x=>x.slug!==a.slug).slice(0,4).map(x=>'<li><a href="/news/'+esc(x.slug)+'/">'+esc(x.title)+'</a></li>').join("");
return '<!doctype html>\n<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>'+esc(title)+'</title><meta name="description" content="'+esc(a.summary.slice(0,160))+'"><meta name="robots" content="'+(a.noindex?'noindex,follow':'index,follow')+'"><link rel="canonical" href="'+url+'"><meta property="og:type" content="article"><meta property="og:title" content="'+esc(a.title)+'"><meta property="og:url" content="'+url+'"><script type="application/ld+json">'+json+'</script><style>body{margin:0;font:16px/1.6 system-ui,sans-serif;background:#f4f6f8;color:#14243a}header{background:#101f35;color:#fff;border-bottom:3px solid #b59a64}nav,main,footer{max-width:1000px;margin:auto;padding:16px 24px}header a{color:#fff;margin-right:18px;text-decoration:none}main{display:grid;grid-template-columns:minmax(0,1fr) 240px;gap:24px}article,aside{background:#fff;border:1px solid #dce2e8;padding:24px;min-width:0}h1{font-size:clamp(1.7rem,4vw,2.4rem);line-height:1.18;margin:12px 0}h2{font-size:1.1rem}a{color:#173d69;overflow-wrap:anywhere}a:focus-visible{outline:3px solid #b59a64}.meta{color:#526174}.lead{font-size:1.08rem;font-weight:600}.label{color:#755a2f;font-weight:700;font-size:.85rem;letter-spacing:.06em}footer{font-size:.85rem;color:#526174}@media(max-width:720px){main{display:block;padding:12px}article,aside{padding:16px}aside{margin-top:12px}nav{padding:12px}}</style></head><body><header><nav aria-label="Main navigation"><a href="/"><strong>FX Broker Updates</strong></a><a href="/news/">News</a><a href="/markets/">Markets</a><a href="/brokers/">Brokers</a></nav></header><main><article><a href="/news/">News</a><p class="label">FINANCIAL NEWS</p><h1>'+esc(a.title)+'</h1><p class="meta">FX Broker Updates · Published <time datetime="'+pub+'">'+pub.slice(0,10)+'</time> · Original announcement <time datetime="'+orig+'">'+orig.slice(0,10)+'</time></p><p class="lead">'+esc(a.summary)+'</p>'+a.content.split(/\r?\n\s*\r?\n/).map(x=>'<p>'+esc(x)+'</p>').join("")+'<p>Original source: <a href="'+esc(a.original_url)+'" rel="noopener noreferrer">'+esc(a.source_name)+'</a></p><p><a href="/news/">Open live news terminal</a></p></article><aside><h2>Related news</h2><ul>'+related+'</ul><p><a href="/news/">All news and live headlines</a></p></aside></main><footer>Financial news and research. Information is not personalized investment advice.</footer></body></html>\n';
}
if(process.argv[1]&&import.meta.url===pathToFileURL(path.resolve(process.argv[1])).href){
const rows=JSON.parse(fs.readFileSync('seo/news-public-articles.json','utf8'));
const legacy=new Set(JSON.parse(fs.readFileSync('seo/public-pages.json','utf8')).pages.map(x=>x.route));
assert.ok(Array.isArray(rows)&&rows.length<=500);
assert.equal(new Set(rows.map(x=>x.slug)).size,rows.length);
for(const a of rows){assert.ok(validArticle(a),'Unsafe or incomplete article');assert.ok(!legacy.has('/news/'+a.slug),'Existing canonical route must not be overwritten');}
for(const a of rows){const file='news/'+a.slug+'/index.html',html=renderArticle(a,rows);
if(process.argv.includes('--write')){fs.mkdirSync(path.dirname(file),{recursive:true});fs.writeFileSync(file,html);}else assert.equal(fs.readFileSync(file,'utf8'),html,'Generated article drift '+a.slug);}
console.log('NEWS_ARTICLE_EXPORT PASS '+rows.length+' original reports; '+rows.filter(a=>!a.noindex).length+' indexable');

const sitemap='<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'+rows.filter(a=>!a.noindex).map(a=>'  <url><loc>https://www.forexbrokerupdates.com/news/'+a.slug+'/</loc><lastmod>'+a.updated_at.slice(0,10)+'</lastmod></url>').join('\n')+'\n</urlset>\n';
if(process.argv.includes('--write'))fs.writeFileSync('news-articles-sitemap.xml',sitemap);else assert.equal(fs.readFileSync('news-articles-sitemap.xml','utf8'),sitemap,'Article sitemap drift');

}
