import Link from "next/link";
import { Activity, BarChart3, Building2, Calculator, CalendarDays, ChartNoAxesCombined, Globe2, Users } from "lucide-react";
import {DesktopPortal} from "@/components/home/desktop-portal";
import {MobileMarketSummary} from "@/components/home/mobile-market-summary";
import { CategoryCards, DailyTools, Hero, NewsBar, SocialCards, UpdatesPanel } from "@/components/home/sections";
import { AdSlot } from "@/components/ads/ad-slot";
import { getSiteConfig } from "@/lib/data/site";
import { getHomeNews } from "@/lib/data/news";
import { JsonLd, organizationJsonLd } from "@/lib/seo";

// Homepage sections and theme are live, admin-managed configuration.
// Render fresh on navigation instead of serving a previous ISR snapshot.
export const dynamic = "force-dynamic";

export default async function HomePage() {
  const config = await getSiteConfig();
  const { homepage: h, visibility: v } = config;
  const per = Math.min(Math.max(Number(h.todays_updates.items_per_panel) || 3, 1), 6);
  const news = v.todays_updates ? await getHomeNews(per) : { broker: [], trading: [], isSample: false };
  return (
    <>
      <JsonLd data={organizationJsonLd(config)} />
      <DesktopPortal now={Date.now()} hero={h.hero.title_line1==="Latest Broker Updates &"&&h.hero.title_line2==="Trading Market News"?{...h.hero,badge:"Forex • Brokers • Markets • News • Tools",title_line1:"Your All-in-One Platform for",title_line2:"Brokers, Markets & Trading Insights",subtitle:"Research brokers, track markets, get financial news, use trading tools and manage your trading journey — all in one place.",primary_label:"Find a Broker",primary_href:"/brokers",secondary_label:"Explore Markets",secondary_href:"/market-quotes"}:h.hero} articles={[...news.trading,...news.broker]} showHero={v.hero} showNews={v.todays_updates} updates={h.todays_updates} partners={v.social_cards?h.social_cards:undefined} daily={v.daily_tools?{cards:h.daily_tools.cards.filter(c=>c.visible!==false&&(c.key==="banner"?config.flags.banner_prompts:c.key==="video"?config.flags.video_scripts:false))}:undefined} newsBar={v.news_bar?h.news_bar:undefined} categories={v.categories?config.categories:undefined} flags={config.flags}/>
      <div className="fx-legacy-home">
      {v.hero && <Hero data={h.hero} />}
      <MobileMarketSummary/>
      <section className="container-site mt-4 fx-mobile-market-tools" aria-label="Market tools"><div className="fx-section-heading"><h2>Market tools</h2><Link href="/free-tools">All tools →</Link></div><div className="fx-market-grid">{[{href:"/market-quotes",title:"Market Quotes",desc:"Forex, gold & crypto",Icon:Activity},{href:"/economic-calendar",title:"Economic Calendar",desc:"Upcoming releases",Icon:CalendarDays},{href:"/currency-strength",title:"Currency Strength",desc:"FX heatmap",Icon:ChartNoAxesCombined},{href:"/market-sentiment",title:"Market Sentiment",desc:"COT positioning",Icon:BarChart3},{href:"/market-intelligence",title:"Market Intelligence",desc:"Macro & central banks",Icon:Globe2},{href:"/trading-calculators",title:"Calculators",desc:"Risk & position size",Icon:Calculator},{href:"/brokers",title:"Broker Directory",desc:"Compare brokers",Icon:Building2},{href:"/ib-programs",title:"IB Intelligence",desc:"Partnership programs",Icon:Users}].map(({href,title,desc,Icon})=><Link key={href} href={href} className="fx-market-card"><span className="fx-mobile-tool-icon"><Icon size={20} aria-hidden="true"/></span><span className="min-w-0"><strong>{title}</strong><small>{desc}</small></span><span aria-hidden="true" className="fx-arrow">›</span></Link>)}</div></section>
      {v.news_bar && <NewsBar data={h.news_bar} />}
      {v.todays_updates && (
        <div className="container-site mt-3 grid gap-3 lg:grid-cols-2">
          <UpdatesPanel kind="broker" plain={h.todays_updates.broker_title_plain} gold={h.todays_updates.broker_title_gold} items={news.broker} perPanel={per} />
          <UpdatesPanel kind="trading" plain={h.todays_updates.trading_title_plain} gold={h.todays_updates.trading_title_gold} items={news.trading} perPanel={per} />
        </div>
      )}
      <section className="container-site mt-4 grid gap-3 sm:grid-cols-2"><Link href="/community" className="fx-market-card"><span><strong>Trader Community</strong><small>Moderated market discussions</small></span><span className="fx-arrow">›</span></Link><Link href="/dashboard/trader" className="fx-market-card"><span><strong>My Trader Workspace</strong><small>Journal, watchlist & trading plan</small></span><span className="fx-arrow">›</span></Link></section>
      {v.daily_tools && <DailyTools data={{cards:h.daily_tools.cards.filter(c=>c.visible!==false&&(c.key==="banner"?config.flags.banner_prompts:c.key==="video"?config.flags.video_scripts:false))}} />}
      {v.social_cards && <SocialCards data={h.social_cards} />}
      {v.categories && <CategoryCards categories={config.categories} />}
      </div>
      {v.advertisement && config.flags.advertisements && <AdSlot placement="home_banner" className="container-site mt-6" />}
    </>
  );
}
