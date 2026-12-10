"use client";
import Link from "next/link";
import {usePathname} from "next/navigation";
import {Home,BarChart3,Landmark,TrendingUp,CalendarDays,Newspaper,Calculator,Users,Shield,ChevronDown,ArrowRight,Globe,LogIn} from "lucide-react";
import {Logo} from "@/components/layout/logo";
import {activeNavigationGroup,activeNavigationHref,buildPublicNavigation} from "@/lib/public-navigation";
import type {NavItem} from "@/types/db";
const icons={home:Home,brokers:Landmark,markets:BarChart3,news:Newspaper,calendar:CalendarDays,tools:Calculator,ib:Users,workspace:TrendingUp};
export function PublicTerminalSidebar({nav,flags,logoUrl,name}:{nav:NavItem[];flags:Record<string,boolean>;logoUrl:string;name:string}){
 const pathname=usePathname();
 const {groups,more}=buildPublicNavigation(nav,flags);
 const active=activeNavigationGroup(pathname,groups);
 const selected=groups.find(g=>g.key===active);
 const current=selected?activeNavigationHref(pathname,[selected,...selected.links]):undefined;
 const moreCurrent=active?undefined:activeNavigationHref(pathname,more);
 return <aside className="fx-public-terminal-sidebar"><div className="fx-public-sidebar-brand"><Logo src={logoUrl} name={name}/></div><nav aria-label="Desktop navigation">{groups.map(g=>{
 const Icon=icons[g.key as keyof typeof icons]??Home;
 return <div key={g.key} className="fx-public-sidebar-item"><Link href={g.href} aria-current={active===g.key&&(current===g.href||!current)?"page":undefined} className={active===g.key?"fx-side-active":""}><Icon size={18}/><span>{g.label}</span></Link>{g.links.length>0&&<details key={pathname+g.href} open={active===g.key&&current!==g.href}><summary aria-label={g.label+" subpages"}><ChevronDown size={14}/></summary><div>{g.links.map(l=><Link key={l.href} href={l.href} aria-current={active===g.key&&current===l.href?"page":undefined}>{l.label}</Link>)}</div></details>}</div>;
 })}</nav><details key={"more:"+pathname} className="fx-side-more" open={!!moreCurrent}><summary><Globe size={16}/>More pages <ChevronDown size={13}/></summary><div>{more.map(n=><Link key={n.href} href={n.href} aria-current={moreCurrent===n.href?"page":undefined}>{n.label}</Link>)}</div></details><section className="fx-public-side-feature"><Shield size={23}/><h2>Your research workspace</h2><p>Market intelligence, broker research, daily content and trading tools.</p><Link href="/dashboard">Member dashboard <ArrowRight size={15}/></Link><Link className="fx-public-side-signin" href="/signup"><LogIn size={14}/> Create account</Link></section></aside>;
}
