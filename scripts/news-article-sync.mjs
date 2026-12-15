// Read only the existing public, RLS-protected production article API.
import fs from 'node:fs';
import path from 'node:path';
import {generatePublicEntries} from './public-entry-generator.mjs';
import assert from 'node:assert/strict';
import {validArticle,renderArticle} from './news-article-export.mjs';
const origin='https://www.forexbrokerupdates.com';
const config=fs.readFileSync('pages/config.js','utf8');
const api=config.match(/url:\s*['"](https:\/\/[a-z0-9-]+\.supabase\.co)['"]/);
const key=config.match(/key:\s*['"](sb_publishable_[A-Za-z0-9_-]+)['"]/);
assert.ok(api&&key,'Only existing public API configuration accepted');
const fields='slug,title,summary,content,original_url,source_name,original_published_at,published_at,updated_at,noindex,content_origin';
const manifest=JSON.parse(fs.readFileSync('seo/public-pages.json','utf8'));
const legacy=new Set(manifest.pages.map(x=>x.route));
const old=JSON.parse(fs.readFileSync('seo/news-public-articles.json','utf8'));
const u=new URL(api[1]+'/rest/v1/news_articles');
for(const [k,v] of Object.entries({select:fields,status:'eq.published',is_sample:'eq.false',content_origin:'eq.original',published_at:'lte.'+new Date().toISOString(),order:'slug.asc',limit:'501'}))u.searchParams.set(k,v);
const res=await fetch(u,{headers:{apikey:key[1],Accept:'application/json'},redirect:'error',signal:AbortSignal.timeout(20000)});
assert.ok(res.ok,'Public article API unavailable: '+res.status);
const raw=await res.json();assert.ok(Array.isArray(raw)&&raw.length<=500,'Article limit or API format');
const dateKeys=['original_published_at','published_at','updated_at'];
const rows=raw.filter(a=>!legacy.has('/news/'+a.slug)).map(a=>{
 for(const k of dateKeys){assert.ok(Number.isFinite(Date.parse(a[k])),'Invalid article date');a[k]=new Date(a[k]).toISOString();}
 assert.ok(validArticle(a),'Unaccepted article: '+String(a.slug));
 // Do not promote a newly exported report without an explicit DB indexability approval.
 return a;
});
assert.equal(new Set(rows.map(a=>a.slug)).size,rows.length);
// Fail closed if public API unexpectedly omits any previous published article.
// Removal/correction workflow must explicitly reconcile withdrawn records before deployment.
for(const a of old)assert.ok(rows.some(b=>b.slug===a.slug),'Previously exported article missing: '+a.slug);
assert.ok(rows.length>=old.length);
const entries=generatePublicEntries(fs.readFileSync('pages/index.html','utf8'),manifest,rows);
const indexed=rows.filter(a=>!a.noindex);
for(const a of rows){
 const dir='news/'+a.slug;
 fs.mkdirSync(dir,{recursive:true});
 const html=renderArticle(a,rows);
 assert.ok(html.includes('rel="canonical" href="'+origin+'/'+dir+'/"'));
 fs.writeFileSync(dir+'/index.html',html);
}
fs.writeFileSync('seo/news-public-articles.json',JSON.stringify(rows,null,2)+'\n');
// Rebuild public navigation and crawl links from the same approved article snapshot.
for(const [file,content] of Object.entries(entries)){fs.mkdirSync(path.dirname(file),{recursive:true});fs.writeFileSync(file,content);}
const xml=s=>String(s).replace(/[&<>"']/g,x=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&apos;'}[x]));
fs.writeFileSync('news-articles-sitemap.xml','<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'+indexed.map(a=>'  <url><loc>'+origin+'/news/'+a.slug+'/</loc><lastmod>'+a.updated_at.slice(0,10)+'</lastmod></url>').join('\n')+'\n</urlset>\n');
// Only genuinely recent original announcements, and only explicitly indexable articles.
const cutoff=Date.now()-2*86400000;
const recent=indexed.filter(a=>Date.parse(a.original_published_at)>=cutoff&&Date.parse(a.published_at)>=cutoff);
fs.writeFileSync('news-sitemap.xml','<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:news="http://www.google.com/schemas/sitemap-news/0.9">\n'+recent.map(a=>'  <url><loc>'+origin+'/news/'+a.slug+'/</loc><news:news><news:publication><news:name>FX Broker Updates</news:name><news:language>en</news:language></news:publication><news:publication_date>'+a.published_at+'</news:publication_date><news:title>'+xml(a.title)+'</news:title></news:news></url>').join('\n')+'\n</urlset>\n');
console.log('NEWS_SYNC PASS '+JSON.stringify({articles:rows.length,indexable:indexed.length,newRoutes:rows.filter(a=>!old.some(b=>a.slug===b.slug)).length,recentNews:recent.length}));
