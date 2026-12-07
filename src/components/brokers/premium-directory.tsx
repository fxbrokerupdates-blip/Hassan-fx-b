import Link from "next/link";
import { LayoutGrid, Scale, ShieldCheck, Globe, Wallet, Monitor, ChartNoAxesCombined, Search, Gift, Newspaper, ChevronRight, Layers } from "lucide-react";
import { PageHeader } from "@/components/news/page-header";
import { directoryInventory, listVerifiedLicenseRecords } from "@/lib/data/brokers";
import { pageNum, str, type RawParams } from "@/lib/params";
import { BrokerComparison } from "@/components/brokers/comparison";
import { BrokerLogo } from "@/components/brokers/broker-logo";
import { SampleBadge } from "@/components/news/badges";
import { BrokerSelectionForm, BrokerCompareSubmit } from "./selection-form";
import styles from "./premium-directory.module.css";

export async function PremiumBrokerDirectory({sp}:{sp:RawParams}){
 const [inventory,licenses]=await Promise.all([directoryInventory(),listVerifiedLicenseRecords()]);
 const all=inventory.brokers, real=all.filter(b=>!b.is_sample);
 const q=str(sp,"q",60),platform=str(sp,"platform",60),jurisdiction=str(sp,"jurisdiction",80),sort=str(sp,"sort",20),regulator=str(sp,"regulator",80),country=str(sp,"country",80),deposit=str(sp,"deposit",20),asset=str(sp,"asset",80);
 const records=(id:string)=>licenses.filter(r=>r.broker_id===id);
 const options=(values:string[])=>[...new Set(values.filter(Boolean))].sort((a,b)=>a.localeCompare(b));
 const platforms=options(all.flatMap(b=>b.platforms??[])),jurisdictions=options(licenses.flatMap(r=>r.jurisdiction?[r.jurisdiction]:[])),regulators=options(licenses.map(r=>r.regulator)),countries=options(real.flatMap(b=>b.countries_served??[])),assets=options(all.flatMap(b=>b.instruments??[]));
 const raw=sp.compare,selected=[...new Set(Array.isArray(raw)?raw:typeof raw==="string"?[raw]:[])].filter(slug=>real.some(b=>b.slug===slug)).slice(0,3);
 const filtered=all.filter(b=>(!q||[b.name,b.slug,b.headquarters??"",...(b.platforms??[])].join(" ").toLowerCase().includes(q.toLowerCase()))&&(!platform||b.platforms?.includes(platform))&&(!jurisdiction||!b.is_sample&&records(b.id).some(r=>r.jurisdiction===jurisdiction))&&(!regulator||!b.is_sample&&records(b.id).some(r=>r.regulator===regulator&&(!jurisdiction||r.jurisdiction===jurisdiction)))&&(!country||!b.is_sample&&b.countries_served?.includes(country))&&(!asset||b.instruments?.includes(asset))&&(!deposit||(deposit==="recorded"?Boolean(b.min_deposit?.trim()):deposit==="missing"?!b.min_deposit?.trim():true)));
 if(sort==="az")filtered.sort((a,b)=>a.name.localeCompare(b.name));if(sort==="za")filtered.sort((a,b)=>b.name.localeCompare(a.name));
 const pages=Math.max(1,Math.ceil(filtered.length/24)),page=Math.min(pageNum(sp),pages),visible=filtered.slice((page-1)*24,page*24);
 const filters={q,platform,jurisdiction,sort,regulator,country,deposit,asset};
 const href=(n=1,compare=true)=>{const p=new URLSearchParams();for(const [k,v] of Object.entries(filters))if(v)p.set(k,v);if(compare)for(const slug of selected)p.append("compare",slug);if(n>1)p.set("page",String(n));return "/brokers"+(p.size?"?"+p.toString():"");};
 const val=(v:string[]|string|null|undefined)=>Array.isArray(v)?v.join(", ")||"Not disclosed":v?.trim()||"Not disclosed";
 const stats=[{label:"Broker profiles",value:inventory.unavailable?"Unavailable":real.length,Icon:Layers},{label:"Profiles with checked entity records",value:inventory.unavailable?"Unavailable":real.filter(b=>records(b.id).length>0).length,Icon:ShieldCheck},{label:"Recorded deposit details",value:inventory.unavailable?"Unavailable":real.filter(b=>b.min_deposit?.trim()).length,Icon:Wallet}];
 const sections=[{href:"/brokers",label:"Broker Directory",Icon:LayoutGrid},{href:"/compare-brokers",label:"Compare Brokers",Icon:Scale},{href:"/broker-regulation",label:"Safety & Regulation",Icon:ShieldCheck}];
 return <>
 <PageHeader title="Find" gold="Broker Profiles Easily" description="Compare published broker information, check regulatory sources and research trading conditions." crumbs={[{name:"Home",path:"/"},{name:"Brokers",path:"/brokers"}]}/>
 <div className={styles.directory} data-premium-broker-directory>
 <div className={styles.ribbon}><nav aria-label="Broker intelligence sections" className={styles.tabs}>{sections.map(({href:link,label,Icon},i)=><Link key={link} href={link} aria-current={i===0?"page":undefined}><Icon size={18}/>{label}</Link>)}</nav><div className={styles.stats}>{stats.map(({label,value,Icon})=><div key={label}><Icon size={22}/><span><strong>{value}</strong><small>{label}</small></span></div>)}</div></div>
 <div className={styles.body}>
 <form role="search" action="/brokers" className={styles.filters}>
 {selected.map(slug=><input type="hidden" name="compare" value={slug} key={slug}/>)}
 <label className={styles.search}><Search size={17}/><span className="sr-only">Search brokers</span><input name="q" aria-label="Search brokers" defaultValue={q} placeholder="Search broker name"/></label>
 {([{name:"country",label:"Country (published)",value:country,items:countries,empty:"All countries"},{name:"regulator",label:"Regulator",value:regulator,items:regulators,empty:"All regulators"},{name:"jurisdiction",label:"License jurisdiction",value:jurisdiction,items:jurisdictions,empty:"All jurisdictions"},{name:"platform",label:"Platform",value:platform,items:platforms,empty:"All platforms"},{name:"asset",label:"Asset class",value:asset,items:assets,empty:"All asset classes"}]).map(f=><label key={f.name}>{f.label}<select name={f.name} aria-label={f.label} defaultValue={f.value}><option value="">{f.empty}</option>{f.items.map(i=><option key={i}>{i}</option>)}</select></label>)}
 <label>Minimum deposit<select name="deposit" aria-label="Minimum deposit" defaultValue={deposit}><option value="">Any disclosure</option><option value="recorded">Recorded details</option><option value="missing">Not recorded</option></select></label>
 <label>Sort<select name="sort" aria-label="Sort" defaultValue={sort}><option value="">Default order</option><option value="az">Name A–Z</option><option value="za">Name Z–A</option></select></label>
 <button className={styles.gold} type="submit">Filter</button>
 </form>
 <p className={styles.notice}>Listings are not endorsements or proof of authorization. Products, costs and eligibility vary by entity and country. <Link href="/broker-regulation">Check official regulator sources.</Link></p>
 {inventory.truncated&&<p role="status" className={styles.notice}>Directory inventory is capped; results may be incomplete.</p>}
 <BrokerComparison compared={selected.flatMap(slug=>real.filter(b=>b.slug===slug))} licenses={licenses} clearHref={href(1,false)}/>
 <BrokerSelectionForm key={selected.join(",")+"|"+page+"|"+JSON.stringify(filters)} selectedCount={selected.length} className={styles.selection}>
 {selected.filter(slug=>!visible.some(b=>b.slug===slug)).map(slug=><input type="hidden" name="compare" value={slug} key={slug}/>)}
 {Object.entries(filters).map(([k,v])=><input type="hidden" name={k} value={v??""} key={k}/>)}
 <input type="hidden" name="page" value={page}/>
 <div className={styles.resultbar}><div><h2>Broker Directory</h2><p>{inventory.unavailable?"Inventory unavailable":filtered.length+" results"} · Select up to 3 for comparison</p></div><div><Link href="/brokers">Reset filters</Link><BrokerCompareSubmit className={styles.gold}/></div></div>
 {visible.length===0?<p className={styles.empty}>{inventory.unavailable?"Broker directory could not be loaded.":"No matching brokers."} <Link href="/brokers">Reset filters</Link></p>:
 <div className={styles.grid}>{visible.map(b=>{const checks=b.is_sample?[]:records(b.id);const facts=[{label:"Regulation",value:checks.length?options(checks.map(r=>r.regulator)).join(", "):"Check profile",Icon:ShieldCheck},{label:"Minimum deposit",value:val(b.min_deposit),Icon:Wallet},{label:"Platforms",value:val(b.platforms),Icon:Monitor},{label:"Instruments",value:val(b.instruments),Icon:ChartNoAxesCombined}];return <article key={b.id} className={styles.card} data-broker-card={b.slug}>
 <div className={styles.cardtop}><div className={styles.logo}><BrokerLogo name={b.name} url={b.logo_url}/></div><div className={styles.identity}><Link href={"/brokers/"+b.slug} className={styles.name}>{b.name}</Link><span className={checks.length?styles.checked:styles.pending}>{b.is_sample?"Sample profile":checks.length?"Entity records checked":"Under review"}</span><SampleBadge show={b.is_sample}/>{b.is_sponsored&&<span className={styles.pending}>Sponsored</span>}</div></div>
 <div className={styles.facts}>{facts.map(({label,value,Icon})=><div key={label}><span><Icon size={14}/>{label}</span><strong>{value}</strong></div>)}</div>
 <div className={styles.actions}><Link href={"/brokers/"+b.slug} className={styles.gold}>View profile <ChevronRight size={15}/></Link><label className={styles.compare}><input type="checkbox" name="compare" aria-label={"Compare "+b.name} value={b.slug} defaultChecked={selected.includes(b.slug)} disabled={b.is_sample}/> Compare</label></div>
 </article>})}</div>}
 </BrokerSelectionForm>
 {pages>1&&<nav aria-label="Broker directory pages" className={styles.pagination}>{page>1&&<Link href={href(page-1)}>Previous</Link>}<span>Page {page} of {pages}</span>{page<pages&&<Link href={href(page+1)}>Next</Link>}</nav>}
 <nav aria-label="More broker research" className={styles.more}><Link href="/broker-promotions"><Gift size={18}/>Broker Promotions</Link><Link href="/broker-updates"><Newspaper size={18}/>Broker News</Link><Link href="/broker-warnings"><ShieldCheck size={18}/>Broker Warnings</Link><Link href="/disclaimer"><Globe size={18}/>Risk Disclaimer</Link></nav>
 </div></div></>;
}
