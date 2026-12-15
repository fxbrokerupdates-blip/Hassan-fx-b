// Deterministic public HTML generator; the original /pages/ shell stays noindex.
// Only explicitly published routes in the manifest may produce indexable entries.
export function generatePublicEntries(template,manifest,articleRows=[]){
 const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const json=s=>JSON.stringify(s).replace(/</g,'\\u003c').replace(/>/g,'\\u003e').replace(/&/g,'\\u0026');
 const origin=manifest.origin;if(origin!=='https://www.forexbrokerupdates.com')throw Error('Unexpected canonical origin');
 const profiles=manifest.profiles.map(b=>({...b,route:'/brokers/'+b.slug,title:b.name+' Broker Profile — FX Broker Updates',heading:b.name+' Broker Profile',description:'Research '+b.name+' published broker records, recorded platforms, funding conditions and entity-specific disclosures.',body:b.short_description}));
 const pages=[...manifest.pages,...profiles],routes=pages.map(p=>p.route),allowed=new Set(routes);
 if(routes.length!==allowed.size||!allowed.has('/')||routes.some(r=>!/^\/(?:[a-z0-9-]+(?:\/[a-z0-9-]+)*)?$/.test(r)||/^\/(?:admin|dashboard|login|signup|logout|forgot-password|reset-password)(?:\/|$)/.test(r)))throw Error('Invalid or private route in public manifest');
 const articleRoutes=articleRows.map(a=>{if(!/^official-[a-f0-9]{32}$/.test(a.slug))throw Error('Invalid exported article route');return '/news/'+a.slug;});if(new Set([...routes,...articleRoutes]).size!==routes.length+articleRoutes.length)throw Error('Duplicate article canonical');const entryRoutes=[...routes,...articleRoutes];
 const path=r=>r==='/'?'/':r+'/';
 const href=(r,label)=>'<a href="'+esc(path(r))+'">'+esc(label)+'</a>';
 const mainRoutes=['/','/brokers','/news','/markets','/economic-calendar','/economic-data','/trading-tools'];
 const coreLinks=manifest.pages.filter(p=>p.route!=='/').map(p=>'<li>'+href(p.route,p.heading)+'</li>').join('');
 const brokerLinks=profiles.map(p=>'<li>'+href(p.route,p.name)+'</li>').join('');
 const entries={};
 for(const p of pages){
  const canonical=origin+path(p.route),socialImage=origin+'/pages/images/logo.png';
  const social='<meta property="og:type" content="'+(p.article?'article':'website')+'"><meta property="og:site_name" content="FX Broker Updates"><meta property="og:title" content="'+esc(p.title)+'"><meta property="og:description" content="'+esc(p.description)+'"><meta property="og:url" content="'+canonical+'"><meta property="og:image" content="'+socialImage+'"><meta name="twitter:card" content="summary"><meta name="twitter:title" content="'+esc(p.title)+'"><meta name="twitter:description" content="'+esc(p.description)+'"><meta name="twitter:image" content="'+socialImage+'">';
  const breadcrumb=p.route==='/'?null:{'@type':'BreadcrumbList',itemListElement:[{'@type':'ListItem',position:1,name:'Home',item:origin+'/'},...(p.slug?[{'@type':'ListItem',position:2,name:'Broker Directory',item:origin+'/brokers/'}]:[]),{'@type':'ListItem',position:p.slug?3:2,name:p.heading,item:canonical}]};
  const graph=[{'@type':p.route==='/'?'WebSite':'WebPage','@id':canonical+'#page',url:canonical,name:p.title,description:p.description,inLanguage:'en'},...(breadcrumb?[breadcrumb]:[])];
  let details='';
  if(p.slug){
   const facts=[['Established',p.founded_year],['Recorded headquarters',p.headquarters],['Recorded platforms',Array.isArray(p.platforms)?p.platforms.join(', '):p.platforms],['Recorded minimum deposit',p.min_deposit]].filter(([,v])=>v!==null&&v!==undefined&&v!=='');
   details='<p>Published profile snapshot: '+esc(manifest.profileSnapshot)+'.</p><dl>'+facts.map(([k,v])=>'<dt>'+esc(k)+'</dt><dd>'+esc(v)+'</dd>').join('')+'</dl>'+(p.is_sponsored?'<p>Sponsored listing.</p>':'')+(p.affiliate_disclosure?'<p>'+esc(p.affiliate_disclosure)+'</p>':'')+'<p>Directory listing is not an endorsement or confirmation of current regulatory authorization. Check the exact legal entity, country eligibility and current terms before trading.</p><p>'+href('/brokers','All brokers')+' · '+href('/brokers/compare','Compare brokers')+' · '+href('/broker-safety','Official regulation resources')+'</p>';
  }else if(p.article){
   const sourceUrl=String(p.article.sourceUrl||'');const source=/^https:\/\/www\.(?:sec\.gov|federalreserve\.gov)\/[a-z0-9._~%\/-]+$/i.test(sourceUrl)?'<p>Original source: <a href="'+esc(sourceUrl)+'" rel="nofollow noopener noreferrer" target="_blank">'+esc(p.article.source||'Official source')+'</a></p>':'';
   details='<p>Published on <time datetime="'+esc(p.article.publishedDate)+'">'+esc(p.article.publishedDate)+'</time></p>'+source+'<p>'+href('/news','Read more published news')+'</p>';
  }else if(p.route==='/brokers'||p.route==='/brokers/compare'){
   details='<h2>Published broker profiles</h2><ul>'+brokerLinks+'</ul>';
  }else if(p.route==='/news'){
   details='<h2>Published reports</h2><ul>'+manifest.pages.filter(x=>x.article).map(x=>'<li>'+href(x.route,x.heading)+'</li>').join('')+articleRows.filter(x=>!x.noindex).map(x=>'<li>'+href('/news/'+x.slug,x.title)+'</li>').join('')+'</ul>';
  }else if(p.route==='/'){
   details='<h2>Explore the website</h2><ul>'+coreLinks+'</ul>';
  }else{
   const related=manifest.pages.filter(x=>x.route!==p.route&&x.route!=='/'&&(x.route.startsWith(p.route+'/')||p.route.startsWith(x.route+'/'))).map(x=>'<li>'+href(x.route,x.heading)+'</li>').join('');
   if(related)details='<h2>Related pages</h2><ul>'+related+'</ul>';
  }
  const breadcrumbHtml=p.route==='/'?'':'<nav aria-label="Breadcrumb">'+href('/','Home')+(p.slug?' › '+href('/brokers','Broker Directory'):'')+' › '+esc(p.heading)+'</nav>';
  const fallback='<main id="main" tabindex="-1"><article class="wrap seo-public-content">'+breadcrumbHtml+'<h1>'+esc(p.heading)+'</h1><p>'+esc(p.body)+'</p>'+details+'<p>Trading leveraged products involves significant risk. Information is educational and not personalized financial advice.</p></article></main>';
  const entry=json({route:p.route,title:p.title,routes:entryRoutes});
  const bootstrap='<script>window.FX_PUBLIC_ENTRY=Object.freeze('+entry+');(function(){function legacy(){var h=location.hash,q=new URLSearchParams(location.search);if(/^#\\//.test(h)||/access_token=|type=recovery|error=/.test(h)||q.has("code")){location.replace("/pages/"+location.search+h);return true;}return false;}legacy();window.addEventListener("hashchange",function(e){if(legacy())e.stopImmediatePropagation();},true);})();</script>';
  let html=template.replace('<head>','<head><base href="/pages/">').replace('<meta name="robots" content="noindex,nofollow">','<meta name="robots" content="index,follow">').replace(/<meta name="description" content="[^"]*">/,'<meta name="description" content="'+esc(p.description)+'">').replace(/<title>[^<]*<\/title>/,'<title>'+esc(p.title)+'</title><link rel="canonical" href="'+canonical+'">'+social+'<script type="application/ld+json">'+json({'@context':'https://schema.org','@graph':graph})+'</script>'+bootstrap);
  html=html.replace(/<body class="route-boot"><script>[\s\S]*?<\/script>/,'<body class="reference-public route-boot">').replace(/<main id="main" tabindex="-1">[\s\S]*?<\/main><script>[\s\S]*?<\/script>/,()=>fallback);
  html=html.replace('<a class="skip" href="#main">','<a class="skip" href="'+path(p.route)+'#main">');
  html=html.replace(/href="#(\/[a-z0-9/-]*)"/g,(match,r)=>allowed.has(r)?'href="'+path(r)+'"':'href="/pages/#'+r+'"');
  html=html.replace(/<footer id="footer" class="footer">[\s\S]*?<\/footer>/,'<footer id="footer" class="footer"><div class="wrap"><p>FX Broker Updates</p><nav aria-label="Public pages">'+mainRoutes.map(r=>href(r,pages.find(x=>x.route===r).heading)).join(' · ')+'</nav></div></footer>');
  html=html.replace('<noscript><p class="wrap">JavaScript is required to load news and navigate this website.</p></noscript>','<noscript><p class="wrap">Enable JavaScript to use interactive tables, charts, filters and calculators. Public information and navigation remain available above.</p></noscript>');
  if(!html.includes('class="wrap seo-public-content"')||!html.includes('content="index,follow"')||!html.includes('rel="canonical" href="'+canonical+'"'))throw Error('Public entry template mismatch: '+p.route);
  entries[p.route==='/'?'index.html':p.route.slice(1)+'/index.html']=html;
 }
 entries['sitemap.xml']='<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'+routes.map(r=>'  <url><loc>'+origin+path(r)+'</loc></url>').join('\n')+'\n</urlset>\n';
 // Let crawlers read the legacy noindex shell. Robots.txt is not an authorization boundary.
 entries['robots.txt']='User-agent: *\nAllow: /\nSitemap: '+origin+'/sitemap.xml\nSitemap: '+origin+'/news-articles-sitemap.xml\nSitemap: '+origin+'/news-sitemap.xml\n';
 return entries;
}
