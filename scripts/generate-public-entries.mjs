// Deterministic public HTML generation. No network or private data access.
import fs from 'node:fs';
import path from 'node:path';
import {generatePublicEntries} from './public-entry-generator.mjs';
const manifest=JSON.parse(fs.readFileSync('seo/public-pages.json','utf8'));
const articles=JSON.parse(fs.readFileSync('seo/news-public-articles.json','utf8'));
for(const [file,content] of Object.entries(generatePublicEntries(fs.readFileSync('pages/index.html','utf8'),manifest,articles))){fs.mkdirSync(path.dirname(file),{recursive:true});fs.writeFileSync(file,content);}
console.log('Generated public SEO entries:',manifest.pages.length+manifest.profiles.length);
