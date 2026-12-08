"use client";
import Link from "next/link";
import {usePathname} from "next/navigation";
import {ChevronDown,Globe} from "lucide-react";
import {SidebarFrame,SidebarLink} from "@/components/layout/premium-sidebar";
import {activeNavigationGroup,activeNavigationHref,buildPublicNavigation} from "@/lib/public-navigation";
import type {NavItem} from "@/types/db";
const icons:Record<string,string>={home:"home",brokers:"broker",markets:"market",news:"news",calendar:"calendar",tools:"tools",ib:"users",workspace:"trading"};
export function PublicTerminalSidebar({nav,flags,logoUrl,name}:{nav:NavItem[];flags:Record<string,boolean>;logoUrl:string;name:string}){
 const pathname=usePathname();
 const {groups,more}=buildPublicNavigation(nav,flags);
 const active=activeNavigationGroup(pathname,groups);
 const selected=groups.find(g=>g.key===active);
 const current=selected?activeNavigationHref(pathname,[selected,...selected.links]):undefined;
 const moreCurrent=active?undefined:activeNavigationHref(pathname,more);
 return <SidebarFrame scope="public" className="fx-public-terminal-sidebar" logoUrl={logoUrl} name={name} title="Research navigation">{({collapsed,expand})=><>
   <nav aria-label="Desktop navigation">{groups.map(g=><div key={g.key} className="fx-public-sidebar-item">
     <SidebarLink href={g.href} label={g.label} icon={icons[g.key]} active={active===g.key&&(current===g.href||!current)} highlight={active===g.key} collapsed={collapsed} className={active===g.key?"fx-side-active":""}/>
     {g.links.length>0&&<details key={pathname+g.href+String(collapsed)} open={active===g.key&&current!==g.href&&!collapsed}><summary aria-label={g.label+" subpages"}><ChevronDown size={14} aria-hidden/></summary><div>{g.links.map(item=><Link key={item.href} href={item.href} aria-current={active===g.key&&current===item.href?"page":undefined}>{item.label}</Link>)}</div></details>}
   </div>)}</nav>
   {collapsed?<button type="button" className="fx-v3-sidebar-more-icon" title="Expand more pages" aria-label="Expand sidebar for more pages" onClick={expand}><Globe size={18} aria-hidden/></button>:<details key={"more:"+pathname} className="fx-side-more" open={!!moreCurrent}><summary><Globe size={16} aria-hidden/>More pages <ChevronDown size={13} aria-hidden/></summary><div>{more.map(n=><Link key={n.href} href={n.href} aria-current={moreCurrent===n.href?"page":undefined}>{n.label}</Link>)}</div></details>}
 </>}</SidebarFrame>;
}
