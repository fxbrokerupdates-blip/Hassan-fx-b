import Link from "next/link";
import { ChevronRight, Globe, Landmark, Newspaper, CalendarDays, BarChart3, Calculator, ShieldCheck, Users, Search, BookOpen, Mail, Sparkles } from "lucide-react";
import { JsonLd, breadcrumbJsonLd } from "@/lib/seo";

export function PageHeader({ title, gold, description, crumbs }: {
  title: string; gold?: string; description?: string; crumbs: { name: string; path: string }[];
}) {
  const path=crumbs.at(-1)?.path??"/";
  const visualPage=path==="/brokers"?"brokers":path==="/market-quotes"||path==="/market-intelligence"?"markets":path==="/news"?"news":path==="/economic-calendar"?"calendar":path==="/trading-calculators"?"tools":path==="/ib-directory"||path==="/ib-programs"?"ib":"";
  const Icon=path.includes("regulation")||path.includes("warnings")?ShieldCheck:path.includes("broker")?Landmark:path.includes("calendar")?CalendarDays:path.includes("news")||path.includes("updates")||path.includes("category")?Newspaper:path.includes("currency")||path.includes("market")||path.includes("macro")?BarChart3:path.includes("central-banks")?Landmark:path.includes("calculator")?Calculator:path.includes("free-tools")?Sparkles:path.includes("community")||path.includes("ib-")?Users:path.includes("search")?Search:path.includes("contact")||path.includes("newsletter")?Mail:path.includes("legal")||path.includes("privacy")||path.includes("terms")||path.includes("disclaimer")?BookOpen:Globe;
  return (
    <section data-full-width={path==="/compare-brokers"?"true":undefined} data-premium-page={visualPage||undefined} className="fx-page-heading border-b border-white/10 bg-[radial-gradient(ellipse_at_top_left,#0d2c52,var(--deep-navy)_60%)]">
      <JsonLd data={breadcrumbJsonLd(crumbs)} />
      <div className="container-site py-4 sm:py-5">
        <nav aria-label="Breadcrumb" className="mb-2 flex flex-wrap items-center gap-1 text-xs text-muted">
          {crumbs.map((c, i) => (
            <span key={c.path} className="flex items-center gap-1">
              {i > 0 && <ChevronRight className="size-3" />}
              {i < crumbs.length - 1 ? <Link href={c.path} className="hover:text-gold-400">{c.name}</Link> : <span aria-current="page">{c.name}</span>}
            </span>
          ))}
        </nav>
        <div className="fx-heading-row"><div className="fx-heading-icon" aria-hidden="true"><Icon size={25} strokeWidth={1.7}/></div><div className="fx-heading-copy"><h1 className="font-display text-2xl font-extrabold sm:text-3xl">{title} {gold && <span className="gold-text">{gold}</span>}</h1>
        {description && <p className="mt-2 max-w-3xl text-white/80">{description}</p>}{visualPage==="brokers"&&<div className="fx-v2-hero-actions"><Link href="/compare-brokers" className="btn-gold px-5 py-2">Compare Brokers</Link><Link href="/broker-regulation" className="btn-outline px-5 py-2">Check Regulation</Link></div>}{visualPage==="markets"&&<div className="fx-v2-hero-actions"><Link href="/market-quotes" className="btn-gold px-5 py-2">Explore Markets</Link><Link href="/currency-strength" className="btn-outline px-5 py-2">Currency Strength</Link></div>}</div></div>
      </div>
    </section>
  );
}
