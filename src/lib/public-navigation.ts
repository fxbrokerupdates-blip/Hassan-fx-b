import type { NavItem } from "@/types/db";

export type NavigationLink = {label:string;href:string};
export type NavigationGroup = NavigationLink & {key:string;links:NavigationLink[]};
export const pathOf = (href:string) => href.split(/[?#]/)[0];
const link = (label:string,href:string):NavigationLink => ({label,href});
const group = (key:string,label:string,href:string,links:NavigationLink[]=[]):NavigationGroup => ({key,label,href,links});
export function isDeferredPublicIb(href:string) { return /^\/ib-(directory|programs)(?:\/|$)/.test(pathOf(href)); }
export function primaryNavigation(flags:Record<string,boolean> = {}):NavigationGroup[] {
  return [
    group("home","Home","/"),
    group("brokers","Brokers","/brokers",[link("Compare brokers","/compare-brokers"),link("Promotions & bonuses","/broker-promotions"),link("License checker","/broker-regulation"),link("Regulatory warnings","/broker-warnings")]),
    group("markets","Markets","/market-quotes",[link("Market overview","/market-intelligence"),link("Currency strength","/currency-strength"),link("Sentiment & COT","/market-sentiment"),link("Central banks","/central-banks"),link("Macroeconomic data","/macroeconomic-data")]),
    group("news","News","/news",[link("Broker updates","/broker-updates"),link("Trading updates","/trading-updates")]),
    group("calendar","Calendar","/economic-calendar"),
    group("tools","Trading Tools","/trading-calculators",[link("All tools","/free-tools"),...(flags.banner_prompts!==false?[link("Banner prompts","/free-tools/banner-prompts")]:[]),...(flags.video_scripts!==false?[link("Video scripts","/free-tools/video-scripts")]:[])]),
    group("workspace","My Workspace","/dashboard",[link("Trading Workspace","/dashboard/trader"),link("Trading journal","/dashboard/trader#journal"),link("Watchlist","/dashboard/trader#watchlist"),link("Trading plan","/dashboard/trader#plan"),...(flags.ai_studio!==false?[link("AI Creator Studio","/dashboard/studio")]:[]),...(flags.saved_content!==false?[link("Saved Content","/dashboard/saved")]:[]),...(flags.notifications!==false?[link("Notifications","/dashboard/notifications")]:[]),link("Community","/community"),link("Settings","/dashboard/settings")]),
  ];
}
export function routeMatches(pathname:string,href:string) {
  const path=pathOf(href);
  return pathname===path || (path!=="/" && pathname.startsWith(path+"/"));
}
export function activeNavigationGroup(pathname:string,groups:NavigationGroup[]):string|undefined {
  if (routeMatches(pathname,"/category")) return "news";
  if (pathname==="/login"||pathname==="/signup") return "workspace";
  let best:{key:string;length:number}|undefined;
  for(const item of groups) for(const entry of [item,...item.links]) {
    const path=pathOf(entry.href);
    if(routeMatches(pathname,entry.href)&&(!best||path.length>best.length)) best={key:item.key,length:path.length};
  }
  return best?.key;
}
export function activeNavigationHref(pathname:string,links:NavigationLink[]):string|undefined {
  // A filtered URL or fragment must not also claim the unfiltered page's active state.
  return links.filter(item=>!/[?#]/.test(item.href)&&routeMatches(pathname,item.href))
    .sort((a,b)=>pathOf(b.href).length-pathOf(a.href).length)[0]?.href;
}
export function buildPublicNavigation(nav:NavItem[],flags:Record<string,boolean>={}) {
  const groups=primaryNavigation(flags);
  const known=new Set(groups.flatMap(g=>[g.href,...g.links.map(l=>l.href)]));
  const more:NavigationLink[]=[];
  const disabled=new Set([...(flags.banner_prompts===false?["/free-tools/banner-prompts"]:[]),...(flags.video_scripts===false?["/free-tools/video-scripts"]:[]),...(flags.ai_studio===false?["/dashboard/studio"]:[]),...(flags.saved_content===false?["/dashboard/saved"]:[]),...(flags.notifications===false?["/dashboard/notifications"]:[])]);
  const byId=new Map(nav.map(n=>[n.id,n]));
  for(const n of [...nav].sort((a,b)=>a.sort_order-b.sort_order)){
    if(n.is_visible===false||isDeferredPublicIb(n.href)||known.has(n.href)||disabled.has(pathOf(n.href))||/dott[\s_-]*plus/i.test(n.label+" "+n.href))continue;
    // CMS can retain legitimate internal/external links but must not add script URLs.
    if(!n.href.startsWith("/")&&!n.href.startsWith("https://"))continue;
    if(n.href.startsWith("//"))continue;
    known.add(n.href);
    const parent=n.parent_id?byId.get(n.parent_id):undefined;
    const key=activeNavigationGroup(pathOf(n.href),groups)??(parent?activeNavigationGroup(pathOf(parent.href),groups):undefined);
    const target=groups.find(g=>g.key===key);
    (target?target.links:more).push(link(n.label,n.href));
  }
  for(const item of [link("Legal & policies","/legal"),link("Contact","/contact")]) if(!known.has(item.href)){known.add(item.href);more.push(item);}
  return {groups,more};
}
