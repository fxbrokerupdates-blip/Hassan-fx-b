"use client";
import Link from "next/link";
import {usePathname} from "next/navigation";
import {Home,Newspaper,ChartNoAxesCombined,Building2,UserRound} from "lucide-react";
import {activeNavigationGroup,primaryNavigation} from "@/lib/public-navigation";
const groups=primaryNavigation();
const items=[{key:"home",label:"Home",Icon:Home},{key:"news",label:"News",Icon:Newspaper},{key:"markets",label:"Markets",Icon:ChartNoAxesCombined},{key:"brokers",label:"Brokers",Icon:Building2},{key:"workspace",label:"Account",Icon:UserRound}];
export function MobileNav(){const pathname=usePathname();const group=activeNavigationGroup(pathname,groups);const active=group==="calendar"?"markets":group;return <nav aria-label="Quick navigation" className="fx-mobile-nav">{items.map(({key,label,Icon})=><Link key={key} href={groups.find(g=>g.key===key)!.href} aria-current={active===key?"page":undefined}><Icon size={21} strokeWidth={active===key?2.4:1.7} aria-hidden/><span>{label}</span></Link>)}</nav>}
