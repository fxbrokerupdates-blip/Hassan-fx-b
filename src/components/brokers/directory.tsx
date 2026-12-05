import Link from "next/link";
import { ArrowRight, BookOpen, Building2, Filter, Globe, Landmark, Scale, Search, ShieldAlert, ShieldCheck } from "lucide-react";
import { BrokerLogo } from "@/components/brokers/broker-logo";
import { PageHeader } from "@/components/news/page-header";
import { directoryInventory, listVerifiedLicenseRecords } from "@/lib/data/brokers";
import { pageNum, str, type RawParams } from "@/lib/params";
import { BrokerComparison } from "@/components/brokers/comparison";
import { SampleBadge } from "@/components/news/badges";

export async function BrokerDirectory({searchParams,basePath="/brokers"}:{searchParams:Promise<RawParams>;basePath?:string}) {
  const sp = await searchParams;
  const q = str(sp, "q", 60);
  const platform = str(sp, "platform", 60);
  const sort = str(sp, "sort", 20);
  const [inventory, licenses] = await Promise.all([directoryInventory(), listVerifiedLicenseRecords()]);
  const all = inventory.brokers;
  const jurisdiction = str(sp, "jurisdiction", 80);
  const records = (id: string) => licenses.filter(r => r.broker_id === id);
  const jurisdictions = [...new Set(licenses.flatMap(r => r.jurisdiction ? [r.jurisdiction] : []))].sort();
  const platforms = [...new Set(all.flatMap(b => b.platforms))].sort();
  const raw = sp.compare;
  const selected = [...new Set(Array.isArray(raw) ? raw : typeof raw === "string" ? [raw] : [])].filter(slug=>all.some(b=>b.slug===slug&&!b.is_sample)).slice(0, 3);
  const compared = selected.flatMap(slug => all.filter(b => b.slug === slug));
  const brokers = all.filter(b => (!q || [b.name, b.slug, b.headquarters ?? "", ...b.platforms].join(" ").toLowerCase().includes(q.toLowerCase())) && (!platform || b.platforms.includes(platform)) && (!jurisdiction || (!b.is_sample && records(b.id).some(r=>r.jurisdiction===jurisdiction))));
  if (sort === "az") brokers.sort((a,b) => a.name.localeCompare(b.name));
  if (sort === "za") brokers.sort((a,b) => b.name.localeCompare(a.name));
  const pageSize=24;
  const pages=Math.max(1,Math.ceil(brokers.length/pageSize));
  const page=Math.min(pageNum(sp),pages);
  const visible=brokers.slice((page-1)*pageSize,page*pageSize);
  const hrefForPage=(n:number)=>{const p=new URLSearchParams();for(const [k,v] of Object.entries({q,platform,jurisdiction,sort}))if(v)p.set(k,v);for(const slug of selected)p.append("compare",slug);if(n>1)p.set("page",String(n));return basePath+"?"+p.toString();};
  const val = (x: string | number | string[] | null | undefined) => Array.isArray(x) ? x.join(", ") || "Not recorded" : x ?? "Not recorded";
  const profileCount=all.filter(b=>!b.is_sample).length;
  const checkedCount=all.filter(b=>!b.is_sample&&records(b.id).length>0).length;
  const hasFilters=Boolean(q||platform||jurisdiction||sort);
  const clearParams=new URLSearchParams();for(const slug of selected)clearParams.append("compare",slug);
  const resetHref=basePath+(clearParams.size?"?"+clearParams.toString():"");
  return (
    <>
      <PageHeader title="Find & compare" gold="Forex brokers" description="Explore broker profiles, compare recorded trading conditions and check official regulatory sources."
        crumbs={[{name:"Home",path:"/"},{name:"Brokers",path:"/brokers"}]} />
      <div className="container-site fx-directory fx-v3-broker-directory">
        <nav aria-label="Broker intelligence sections" className="fx-v3-broker-nav">
          {[{href:basePath,label:"Directory",Icon:Building2},{href:"/compare-brokers",label:"Compare brokers",Icon:Scale},{href:"/broker-regulation",label:"License checker",Icon:ShieldCheck},{href:"/broker-warnings",label:"Regulatory warnings",Icon:ShieldAlert},{href:"/broker-promotions",label:"Broker offers",Icon:BookOpen}].map(({href,label,Icon},i)=><Link href={href} key={href} aria-current={i===0?"page":undefined}><Icon size={17} aria-hidden="true"/><span>{label}</span></Link>)}
        </nav>
        <section aria-label="Broker directory overview" className="fx-v3-broker-stats">
          {[{label:"Broker profiles",value:inventory.unavailable?"Unavailable":profileCount,Icon:Building2},{label:"Profiles with checked records",value:checkedCount,Icon:ShieldCheck},{label:"Platforms recorded",value:platforms.length,Icon:Globe},{label:"Matching results",value:inventory.unavailable?"Unavailable":brokers.length,Icon:Filter}].map(({label,value,Icon})=><div className="fx-v3-broker-stat" key={label}><span className="fx-v3-stat-icon"><Icon size={21} aria-hidden="true"/></span><div><small>{label}</small><strong>{value}</strong></div></div>)}
        </section>
        <section className="fx-v3-broker-filter-panel" aria-label="Find a broker">
          <div className="fx-v3-filter-heading"><div><h2>Find a broker</h2><p>Search the directory by name, platform or recorded jurisdiction.</p></div>{hasFilters&&<Link className="fx-v3-reset" href={resetHref}>Reset filters</Link>}</div>
          <form className="fx-directory-filters fx-v3-broker-filters" role="search">
            {selected.map(slug=><input type="hidden" name="compare" value={slug} key={slug}/>)}
            <label><span>Broker name</span><div className="fx-v3-search-field"><Search size={17} aria-hidden="true"/><input name="q" defaultValue={q} placeholder="Search brokers..." className="input" aria-label="Search brokers" /></div></label>
            <label><span>Platform</span><select name="platform" defaultValue={platform} className="input" aria-label="Platform"><option value="">All platforms</option>{platforms.map(p=><option key={p}>{p}</option>)}</select></label>
            <label><span>License jurisdiction</span><select name="jurisdiction" defaultValue={jurisdiction} className="input" aria-label="License jurisdiction"><option value="">All jurisdictions</option>{jurisdictions.map(j=><option key={j}>{j}</option>)}</select></label>
            <label><span>Sort by</span><select name="sort" defaultValue={sort} className="input" aria-label="Sort"><option value="">Featured first</option><option value="az">Name A–Z</option><option value="za">Name Z–A</option></select></label>
            <button className="fx-v3-broker-primary" type="submit"><Filter size={16} aria-hidden="true"/>Filter</button>
          </form>
        </section>
        {inventory.truncated&&<p role="status" className="fx-v3-broker-note">Directory inventory is capped; results may be incomplete.</p>}
        <div className="fx-v3-broker-note"><ShieldAlert size={19} aria-hidden="true"/><p>Directory listings are not endorsements or confirmation of authorization. Recorded terms may vary by legal entity and jurisdiction. Confirm eligibility and licenses with official sources; leveraged trading involves risk.</p><Link href="/broker-regulation">Check regulation <ArrowRight size={14} aria-hidden="true"/></Link></div>
        <BrokerComparison compared={compared} licenses={licenses} clearHref={basePath+"?"+new URLSearchParams(Object.entries({q,platform,jurisdiction,sort}).filter(([,v])=>v!==undefined) as [string,string][]).toString()}/>
        <section aria-label="Broker listings">
          <form>
            {selected.filter(slug=>!visible.some(b=>b.slug===slug)).map(slug=><input type="hidden" name="compare" value={slug} key={slug}/>)}
            <input type="hidden" name="page" value={page}/><input type="hidden" name="jurisdiction" value={jurisdiction ?? ""}/><input type="hidden" name="q" value={q ?? ""}/><input type="hidden" name="platform" value={platform ?? ""}/><input type="hidden" name="sort" value={sort ?? ""}/>
            <div className="fx-v3-broker-list-heading"><div><h2>Broker directory</h2><p>{brokers.length} results · {brokers.length?((page-1)*pageSize+1)+"–"+Math.min(page*pageSize,brokers.length)+" shown":"No profiles shown"} · Select up to 3 for comparison</p></div><button type="submit" className="fx-v3-broker-primary"><Scale size={17} aria-hidden="true"/>Compare selected</button></div>
            {brokers.length === 0 ? <div className="fx-v3-broker-empty"><Search size={30} aria-hidden="true"/><h3>{inventory.unavailable?"Broker directory could not be loaded.":"No matching brokers."}</h3><p>Try a different search or clear your filters.</p><Link href={basePath} className="fx-v3-broker-primary">Reset filters</Link></div> :
            <div className="fx-directory-list fx-v3-broker-grid">
              {visible.map(b=>{
                const count=b.is_sample?0:records(b.id).length;
                return <article key={b.id} className="fx-directory-row fx-v3-broker-card">
                  <div className="fx-v3-broker-identity"><BrokerLogo name={b.name} url={b.logo_url}/><div className="fx-v3-broker-name"><Link href={`/brokers/${b.slug}`}>{b.name}</Link>{b.is_sample?<SampleBadge show/>:<span className="fx-v3-broker-status" data-record-status={count?"checked":"pending"}>{count?<ShieldCheck size={14} aria-hidden="true"/>:<ShieldAlert size={14} aria-hidden="true"/>}{count?`${count} entity license record(s) checked`:"License verification pending"}</span>}{b.is_sponsored&&<span className="fx-v3-sponsored">Sponsored</span>}</div></div>
                  <dl className="fx-v3-broker-specs"><div><dt>Recorded platforms</dt><dd className="fx-v3-broker-value">{val(b.platforms)}</dd></div><div><dt>Recorded minimum deposit</dt><dd className="fx-v3-broker-value">{val(b.min_deposit)}</dd></div></dl>
                  <div className="fx-v3-broker-actions"><Link href={`/brokers/${b.slug}`} className="fx-v3-broker-primary">View profile <ArrowRight size={15} aria-hidden="true"/></Link><label className="fx-v3-broker-compare"><input type="checkbox" aria-label={`Compare ${b.name}`} name="compare" value={b.slug} disabled={b.is_sample} defaultChecked={selected.includes(b.slug)}/> Compare</label></div>
                </article>;
              })}
            </div>}
          </form>
          {pages>1&&<nav aria-label="Broker directory pages" className="fx-v3-broker-pagination">{page>1&&<Link className="fx-v3-broker-secondary" href={hrefForPage(page-1)}>Previous</Link>}<span>Page {page} of {pages}</span>{page<pages&&<Link className="fx-v3-broker-secondary" href={hrefForPage(page+1)}>Next</Link>}</nav>}
        </section>
        <section aria-label="Broker research resources" className="fx-v3-broker-help"><Landmark size={24} aria-hidden="true"/><div><h2>Research before opening an account</h2><p>Review official license records, entity restrictions and regulator warnings.</p></div><Link href="/broker-warnings" className="fx-v3-broker-secondary">Safety & warnings</Link><Link href="/disclaimer" className="fx-v3-broker-secondary">Risk disclaimer</Link></section>
      </div>
    </>
  );
}
