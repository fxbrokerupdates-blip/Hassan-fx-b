// Dated publisher observations only. No forecast estimates or live mutable index pages.
// This seed is gated: import only after isolated archive backup/restore and provider read-side acceptance.
const sources=[
  {
    "provider": "Stats NZ",
    "currency": "NZD",
    "license": "https://www.stats.govt.nz/about-us/copyright/",
    "attribution": "This work is based on/includes Stats NZ’s data which are licensed by Stats NZ for reuse under the Creative Commons Attribution 4.0 International licence.",
    "timeEvidence": "Published release pages, 10:45 New Zealand local time.",
    "releases": [
      {
        "period": "2026-Q2",
        "utc": "2026-07-20T22:45:00Z",
        "source": "https://www.stats.govt.nz/information-releases/consumers-price-index-june-2026-quarter/",
        "values": {
          "nz-cpi-qoq": "1.5%",
          "nz-cpi-yoy": "4.1%"
        }
      },
      {
        "period": "2026-Q3",
        "utc": "2026-10-21T21:45:00Z",
        "source": "https://www.stats.govt.nz/information-releases/consumers-price-index-september-2026-quarter/",
        "values": {
          "nz-cpi-qoq": "0.7%",
          "nz-cpi-yoy": "3.7%"
        }
      }
    ],
    "metrics": {
      "nz-cpi-qoq": "New Zealand CPI, quarter on quarter",
      "nz-cpi-yoy": "New Zealand CPI, year on year"
    }
  },
  {
    "provider": "Statistics Bureau of Japan",
    "currency": "JPY",
    "license": "https://www.stat.go.jp/english/info/riyou.htm",
    "attribution": "Source: Statistics Bureau, Ministry of Internal Affairs and Communications, Japan (data adapted).",
    "timeEvidence": "https://www.stat.go.jp/english/data/cpi/1582.htm and https://www.stat.go.jp/english/data/cpi/1585.html (08:30 JST).",
    "releases": [
      {
        "period": "2026-09",
        "utc": "2026-10-22T23:30:00Z",
        "source": "https://www.stat.go.jp/info/mail/pdf/20261023_no1910.pdf",
        "values": {
          "jp-cpi-yoy": "2.1%",
          "jp-cpi-ex-fresh-yoy": "2.1%",
          "jp-cpi-ex-fresh-energy-yoy": "2.4%"
        }
      },
      {
        "period": "2026-10",
        "utc": "2026-11-19T23:30:00Z",
        "source": "https://www.stat.go.jp/info/mail/pdf/20261120_no1917.pdf",
        "values": {
          "jp-cpi-yoy": "2.3%",
          "jp-cpi-ex-fresh-yoy": "2.2%",
          "jp-cpi-ex-fresh-energy-yoy": "2.2%"
        }
      }
    ],
    "metrics": {
      "jp-cpi-yoy": "Japan CPI, all items, year on year",
      "jp-cpi-ex-fresh-yoy": "Japan CPI excluding fresh food, year on year",
      "jp-cpi-ex-fresh-energy-yoy": "Japan CPI excluding fresh food and energy, year on year"
    }
  },
  {
    "provider": "Swiss Federal Statistical Office",
    "currency": "CHF",
    "license": "https://www.bfs.admin.ch/en/terms-of-use",
    "licenseEvidence": "https://statistik.admin.ch/en/asset/36670277 (free commercial use of published official statistical results from 15 July 2026, source attribution required)",
    "attribution": "Source: Swiss Federal Statistical Office (FSO), Swiss Consumer Price Index; data adapted.",
    "timeEvidence": "https://dam-api.bfs.admin.ch/hub/api/dam/assets/36353838/master (08:30 Zurich local time).",
    "releases": [
      {
        "period": "2026-10",
        "utc": "2026-11-03T07:30:00Z",
        "source": "https://www.bfs.admin.ch/en/newnsb/UA8hylpLYO6i",
        "values": {
          "ch-cpi-mom": "0.2%",
          "ch-cpi-yoy": "1.5%"
        }
      },
      {
        "period": "2026-11",
        "utc": "2026-12-02T07:30:00Z",
        "source": "https://www.bfs.admin.ch/en/newnsb/ahdpI2kd9Lw7",
        "values": {
          "ch-cpi-mom": "-0.3%",
          "ch-cpi-yoy": "1.4%"
        }
      }
    ],
    "metrics": {
      "ch-cpi-mom": "Swiss CPI, month on month",
      "ch-cpi-yoy": "Swiss CPI, year on year"
    }
  }
];
export const regionalAttribution=Object.freeze(Object.fromEntries(sources.map(s=>[s.provider,s.attribution])));
export const regionalEvidence=Object.freeze(sources.map(({provider,currency,license,licenseEvidence,timeEvidence,releases})=>({provider,currency,license,licenseEvidence,timeEvidence,releases:releases.map(({period,utc,source})=>({period,utc,source}))})));
const identity=r=>JSON.stringify([r.provider,r.currency,r.series_key,r.reference_period,r.release_stage,new Date(r.released_at).toISOString(),r.value_kind,r.metric]);
export function regionalVintageRows(now=new Date()){
 if(!Number.isFinite(+now))throw Error('Invalid import clock');
 const rows=[];
 for(const s of sources){
  for(let i=0;i<s.releases.length;i++){
   const cur=s.releases[i],prior=s.releases[i-1];
   if(Date.parse(cur.utc)>+now)throw Error('Future publication');
   for(const [series_key,metric] of Object.entries(s.metrics)){
    const build=(kind,release)=>({provider:s.provider,currency:s.currency,series_key,reference_period:cur.period,release_stage:'initial',released_at:cur.utc,observed_at:now.toISOString(),value_kind:kind,metric,value_text:release.values[series_key],source_url:release.source});
    const actual=build('actual',cur);
    if(!/^[+-]?\d+(?:\.\d+)?%$/.test(actual.value_text))throw Error('Invalid publisher value');
    rows.push(actual);
    if(prior){const previous=build('previous',prior);if(!/^[+-]?\d+(?:\.\d+)?%$/.test(previous.value_text))throw Error('Invalid prior publisher value');rows.push(previous);}
   }
  }
 }
 return rows;
}
export function appendRegionalVintages(seed,now=new Date()){
 if(seed?.schema!==1||seed.mode!=='dated-official-archive-snapshot'||!Array.isArray(seed.rows)||seed.rows.length<275||seed.rows.length>25000)throw Error('Invalid archive seed');
 const rows=[...seed.rows],keys=new Map();
 for(const r of rows){const id=identity(r);if(!keys.has(id))keys.set(id,new Set());keys.get(id).add(r.value_text);}
 for(const row of regionalVintageRows(now)){
  const id=identity(row),present=keys.get(id);
  if(present){if(present.size!==1||!present.has(row.value_text))throw Error('Conflicting regional observation: '+row.series_key+' '+row.reference_period);continue;}
  rows.push(row);keys.set(id,new Set([row.value_text]));
 }
 if(rows.length>25000)throw Error('Archive capacity gate reached');
 const added=rows.length-seed.rows.length;
 return {archive:{...seed,asOf:added?now.toISOString().slice(0,10):seed.asOf,rows},added};
}
