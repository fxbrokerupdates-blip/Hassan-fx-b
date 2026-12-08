import {activeMemberHref} from "@/lib/member-navigation";
export interface SidebarItem {href:string;label:string;icon:string;group?:string;badge?:number}
export function activeSidebarHref(pathname:string,search:URLSearchParams,items:readonly SidebarItem[]){
  if(pathname.startsWith("/dashboard"))return activeMemberHref(pathname,search,items);
  let best:{href:string;score:number}|undefined;
  for(const item of items){
    const [path,query]=item.href.split("?");
    if(pathname!==path&&(path==="/admin"||path==="/"||!pathname.startsWith(path+"/")))continue;
    const params=[...new URLSearchParams(query).entries()];
    if(!params.every(([key,value])=>search.get(key)===value))continue;
    const score=path.length*100+(pathname===path?50:0)+params.length;
    if(!best||score>best.score)best={href:item.href,score};
  }
  return best?.href;
}
const memberGroups:Record<string,string>={
 "/dashboard":"Workspace","/dashboard/trader":"Workspace","/dashboard/saved":"Workspace","/dashboard/notifications":"Workspace",
 "/dashboard/brokers":"Brokers & IB","/dashboard/broker-directory":"Brokers & IB","/dashboard/ib":"Brokers & IB",
 "/dashboard/market-watch":"Markets & tools","/dashboard/calendar":"Markets & tools","/dashboard/tools":"Markets & tools",
 "/dashboard/news":"News & content","/dashboard/prompts":"News & content","/dashboard/scripts":"News & content","/dashboard/studio":"News & content","/dashboard/history":"News & content","/dashboard/community":"News & content",
 "/dashboard/profile":"Account","/dashboard/settings":"Account","/dashboard/support":"Account"
};
export function groupMemberItems(items:readonly SidebarItem[],preferred:readonly SidebarItem[]=[]):SidebarItem[]{
  // Retain the server-filtered item inventory; desktop presentation may supply preferred labels.
  const labels=new Map(preferred.map(i=>[i.href,i]));
  const unique=new Map<string,SidebarItem>();
  for(const item of items)if(!unique.has(item.href))unique.set(item.href,{...item,label:labels.get(item.href)?.label??item.label,icon:labels.get(item.href)?.icon??item.icon,group:memberGroups[item.href.split("?")[0]]??"Account"});
  const order=["Workspace","Brokers & IB","Markets & tools","News & content","Account"];
  return [...unique.values()].sort((a,b)=>order.indexOf(a.group!)-order.indexOf(b.group!));
}
export function groupSidebarItems(items:readonly SidebarItem[]){
  const groups=new Map<string,SidebarItem[]>();
  for(const item of items){const name=item.group??"Navigation";if(!groups.has(name))groups.set(name,[]);groups.get(name)!.push(item);}
  return [...groups.entries()];
}
