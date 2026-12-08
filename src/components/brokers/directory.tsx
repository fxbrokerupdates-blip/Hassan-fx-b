import Link from "next/link";
import { Building2,Scale,ShieldCheck,Newspaper,BookOpen,Landmark } from "lucide-react";
import {PremiumPanel} from "@/components/layout/premium-v2";
import {ResearchStats} from "@/components/layout/research-widgets";
import { PageHeader } from "@/components/news/page-header";
import { directoryInventory, listVerifiedLicenseRecords } from "@/lib/data/brokers";
import { pageNum, str, type RawParams } from "@/lib/params";
import { BrokerComparison } from "@/components/brokers/comparison";
import { SampleBadge } from "@/components/news/badges";
import { PremiumBrokerDirectory } from "@/components/brokers/premium-directory";

export async function BrokerDirectory({searchParams,basePath="/brokers"}:{searchParams:Promise<RawParams>;basePath?:string}) {
  const sp = await searchParams;
  if(basePath==="/brokers") return <PremiumBrokerDirectory sp={sp}/>;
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
  const val = (x: string | number | string[] | null | undefined) => Array.isArray(x) ? x.join(", ") || "Not disclosed" : x ?? "Not disclosed";
  return (
    <>
      <PageHeader title="Find" gold="Broker Profiles Easily" description="Research broker profiles and compare published information. A listing is not an endorsement or proof of a license."
        crumbs={[{name:"Home",path:"/"},{name:"Brokers",path:"/brokers"}]} />
      <div className="container-site py-8 fx-directory fx-v2-directory">
        <form className="mb-6 grid gap-2 sm:grid-cols-[2fr_1fr_1fr_1fr_auto] fx-directory-filters" role="search">
          {selected.map(slug=><input type="hidden" name="compare" value={slug} key={slug}/>)}
          <input name="q" defaultValue={q} placeholder="Search name or platform" className="input" aria-label="Search brokers" />
          <select name="platform" defaultValue={platform} className="input" aria-label="Platform"><option value="">All platforms</option>{platforms.map(p=><option key={p}>{p}</option>)}</select>
          <select name="jurisdiction" defaultValue={jurisdiction} className="input" aria-label="License jurisdiction"><option value="">All jurisdictions</option>{jurisdictions.map(j=><option key={j}>{j}</option>)}</select>
          <select name="sort" defaultValue={sort} className="input" aria-label="Sort"><option value="">Featured first</option><option value="az">Name A–Z</option><option value="za">Name Z–A</option></select>
          <button className="btn-gold px-5">Filter</button>
        </form>
        <nav aria-label="Broker intelligence sections" className="fx-v2-featurelinks">{[{href:"/compare-brokers",label:"Compare Brokers",desc:"Compare published trading conditions",Icon:Scale},{href:"/broker-regulation",label:"Regulation Check",desc:"Find official license records",Icon:ShieldCheck},{href:"/brokers",label:"Broker Reviews",desc:"Explore broker profiles and reviews",Icon:Newspaper},{href:"/broker-warnings",label:"Broker Safety",desc:"Research regulator warnings",Icon:ShieldCheck},{href:"/broker-promotions",label:"Broker Offers",desc:"Review source-checked offers",Icon:BookOpen}].map(({href,label,desc,Icon})=><Link href={href} key={label}><Icon size={31}/><span><b>{label}</b><small>{desc}</small></span></Link>)}</nav>
        <div className="card-plain mb-5 p-4 text-sm text-white/75 fx-directory-overview">
          <strong className="text-gold-400">{inventory.unavailable?"Broker inventory unavailable":`${all.filter(b=>!b.is_sample).length} broker profiles`}</strong> · {all.filter(b=>!b.is_sample && records(b.id).length>0).length} profiles with checked entity license records.
          <p className="mt-1">Products, costs and eligibility depend on the legal entity and country. Confirm licenses directly with the regulator before opening an account.</p>
        </div>
        <ResearchStats items={[{label:"Broker profiles",value:inventory.unavailable?"Unavailable":all.filter(b=>!b.is_sample).length},{label:"Recorded license checks",value:all.filter(b=>!b.is_sample&&records(b.id).length>0).length},{label:"Matched profiles",value:inventory.unavailable?"Unavailable":brokers.length},{label:"Platforms listed",value:platforms.length}]}/>
        {inventory.truncated&&<p role="status" className="mb-3 text-sm text-muted">Directory inventory is capped; results may be incomplete.</p>}

        <BrokerComparison compared={compared} licenses={licenses} clearHref={basePath+"?"+new URLSearchParams(Object.entries({q,platform,jurisdiction,sort}).filter(([,v])=>v!==undefined) as [string,string][]).toString()}/>
        <div className="fx-v2-directory-grid"><section className="fx-v2-panel"><h2 className="section-title mb-3">Broker Directory</h2><form>
          {selected.filter(slug=>!visible.some(b=>b.slug===slug)).map(slug=><input type="hidden" name="compare" value={slug} key={slug}/>)}
          <input type="hidden" name="page" value={page}/><input type="hidden" name="jurisdiction" value={jurisdiction ?? ""}/><input type="hidden" name="q" value={q ?? ""}/><input type="hidden" name="platform" value={platform ?? ""}/><input type="hidden" name="sort" value={sort ?? ""}/>
          <div className="mb-4 flex flex-wrap items-center justify-between gap-2"><p className="text-sm text-muted">{brokers.length} results · Select up to 3 for comparison</p><button className="btn-gold px-5">Compare selected</button></div>
          {brokers.length === 0 ? <p className="rounded-xl border border-dashed border-white/15 p-12 text-center text-white/70">{inventory.unavailable?"Broker directory could not be loaded.":"No matching brokers."} <Link href={basePath} className="text-gold-400">Reset filters</Link></p> :
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3 fx-directory-list">
          <div className="fx-directory-columns" aria-hidden="true"><span>Broker / recorded status</span><span>Trading platforms</span><span>Minimum deposit</span><span>Research actions</span></div>
          {visible.map(b=><article key={b.id} data-broker-card={b.slug} className="card-plain p-4 fx-directory-row">
            <div className="flex items-start gap-3 fx-directory-name"><span className="grid size-12 shrink-0 place-items-center rounded-lg bg-white"><Building2 className="size-6 text-navy-800"/></span><div className="min-w-0 flex-1"><Link href={`/brokers/${b.slug}`} className="font-condensed text-xl font-semibold hover:text-gold-400">{b.name}</Link><p className="text-xs text-muted">{b.is_sample ? "Sample profile" : records(b.id).length ? `${records(b.id).length} entity license record(s) checked` : "License verification pending"}</p><SampleBadge show={b.is_sample}/>{b.is_sponsored && <span className="badge-warm">Sponsored</span>}</div></div>
            <p className="mt-3 text-sm text-white/75 fx-directory-platform"><span>Platforms</span> {val(b.platforms)}</p><p className="mt-1 text-sm text-white/75 fx-directory-deposit"><span>Minimum deposit</span> {val(b.min_deposit)}</p>
            <div className="mt-4 flex items-center justify-between gap-2 border-t border-white/10 pt-3 fx-directory-actions"><label className="flex items-center gap-2 text-sm"><input type="checkbox" aria-label={`Compare ${b.name}`} name="compare" value={b.slug} disabled={b.is_sample} defaultChecked={selected.includes(b.slug)}/> Compare</label><Link href={`/brokers/${b.slug}`} className="text-sm text-gold-400">View profile</Link></div>
          </article>)}</div>}
        </form>
        {pages>1&&<nav aria-label="Broker directory pages" className="mt-5 flex flex-wrap items-center justify-center gap-4">{page>1&&<Link className="btn-outline px-3 py-2" href={hrefForPage(page-1)}>Previous</Link>}<span className="text-sm text-muted">Page {page} of {pages}</span>{page<pages&&<Link className="btn-outline px-3 py-2" href={hrefForPage(page+1)}>Next</Link>}</nav>}</section><aside className="fx-v2-directory-rail"><PremiumPanel title="Featured comparison" href="/compare-brokers" Icon={Landmark}><div className="fx-v2-compare-cards">{all.filter(b=>!b.is_sample).slice(0,3).map(b=><Link key={b.id} href={"/brokers/"+b.slug}><b>{b.name}</b><small>{records(b.id).length?"Recorded licence check":"Verification pending"}</small><dl><dt>Minimum deposit</dt><dd>{val(b.min_deposit)}</dd><dt>Platforms</dt><dd>{val(b.platforms)}</dd></dl></Link>)}</div>{!all.some(b=>!b.is_sample)&&<p className="fx-v2-empty">No profiles available for comparison.</p>}</PremiumPanel><PremiumPanel title="Broker Safety & Tips" href="/broker-warnings" Icon={ShieldCheck}><div className="fx-v2-tip-links"><Link href="/broker-regulation">How to verify regulation →</Link><Link href="/broker-warnings">Regulatory red flags →</Link><Link href="/disclaimer">Risk disclaimer →</Link></div></PremiumPanel></aside></div>
      </div>
    </>
  );
}
