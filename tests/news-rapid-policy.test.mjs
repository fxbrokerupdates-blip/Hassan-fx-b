// URL gate regression only; these are synthetic URL test vectors, not news observations.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const src=fs.readFileSync('pages/app.js','utf8');
const a=src.indexOf(' const rapidURLRules=['),b=src.indexOf(' const itemKey=',a);
assert.ok(a>=0&&b>a);
const allowed=vm.runInNewContext(src.slice(a,b)+'\nrapidURLAllowed');
const valid=[
 'https://www.federalreserve.gov/newsevents/pressreleases/monetary20261209a.htm',
 'https://www.bankofcanada.ca/2026/12/fad-press-release-2026-12-09/',
 'https://www.rba.gov.au/media-releases/2026/mr-26-35.html',
 'https://www.bls.gov/news.release/archives/cpi_12102026.htm',
 'https://www.dol.gov/newsroom/releases/eta/eta20261210',
 'https://www.bea.gov/news/2026/personal-income-and-outlays-october-2026',
 'https://www.eia.gov/pressroom/releases/press595.php',
 'https://www.sec.gov/newsroom/press-releases/2026-131-sec-proposes-amendments',
 'https://www.consumerfinance.gov/about-us/newsroom/cfpb-announces-finalization/'
];
for(const url of valid){assert.ok(allowed(url),url);assert.equal(allowed(url.replace('https:','http:')),false);assert.equal(allowed(url+'?redirect=bad'),false);assert.equal(allowed(url.replace('https://','https://evil.example@')),false);}
for(const url of ['javascript:alert(1)','https://www.federalreserve.gov.evil.example/newsevents/pressreleases/monetary20261209a.htm','https://www.bls.gov/news.release/cpi.toc.htm','https://www.bankofcanada.ca/2026/12/unrelated/','https://www.census.gov/retail/index.html',null])assert.equal(allowed(url),false);
console.log('MULTI_SOURCE_RAPID_URL_GATE PASS');
