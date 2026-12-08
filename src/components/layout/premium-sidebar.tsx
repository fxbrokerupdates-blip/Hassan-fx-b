"use client";
import Link from "next/link";
import {createPortal} from "react-dom";
import {usePathname,useSearchParams} from "next/navigation";
import {Suspense,useCallback,useEffect,useId,useState,useSyncExternalStore,type ReactNode} from "react";
import {Activity,BarChart3,Bell,Bookmark,Building2,CalendarDays,Calculator,ChevronDown,ChevronLeft,ChevronRight,Clock,Cpu,Download,FileText,Flag,Heart,History,Home,Image as ImageIcon,Inbox,Landmark,LayoutDashboard,LifeBuoy,Link2,Mail,Megaphone,Newspaper,Radio,RefreshCw,Rss,Settings,Shield,Sparkles,Tag,ToggleLeft,TrendingUp,Trophy,User,Users,Video} from "lucide-react";
import {Logo} from "@/components/layout/logo";
import {activeSidebarHref,groupSidebarItems,type SidebarItem} from "@/lib/sidebar-navigation";

const ICONS:Record<string,React.ComponentType<{className?:string;"aria-hidden"?:boolean}>>={
 market:BarChart3,calendar:CalendarDays,tools:Calculator,community:Users,dashboard:LayoutDashboard,broker:Landmark,trading:TrendingUp,news:Newspaper,prompts:ImageIcon,scripts:Video,studio:Sparkles,brokers:Heart,saved:Bookmark,history:History,bell:Bell,user:User,settings:Settings,help:LifeBuoy,home:Home,file:FileText,shield:Shield,live:Radio,chart:BarChart3,trophy:Trophy,trending:TrendingUp,users:Users,download:Download,tag:Tag,building:Building2,image:ImageIcon,video:Video,flag:Flag,rss:Rss,refresh:RefreshCw,sparkles:Sparkles,cpu:Cpu,clock:Clock,megaphone:Megaphone,mail:Mail,inbox:Inbox,toggle:ToggleLeft,link:Link2,activity:Activity
};
type Scope="public"|"member"|"admin";
const memory=new Map<string,boolean>();
const prefEvent="fx-v3-sidebar-preference";
const subscribe=(callback:()=>void)=>{window.addEventListener("storage",callback);window.addEventListener(prefEvent,callback);return()=>{window.removeEventListener("storage",callback);window.removeEventListener(prefEvent,callback);};};
const serverSnapshot=()=>false;
function useSidebarPreference(scope:Scope){
 const key="fxbu_sidebar_v3_"+scope;
 const snapshot=useCallback(()=>{try{const value=localStorage.getItem(key);return value===null?(memory.get(key)??false):value==="collapsed";}catch{return memory.get(key)??false;}},[key]);
 const collapsed=useSyncExternalStore(subscribe,snapshot,serverSnapshot);
 const setCollapsed=useCallback((value:boolean)=>{memory.set(key,value);try{localStorage.setItem(key,value?"collapsed":"expanded");}catch{/* Storage disabled: retain in-memory preference. */}window.dispatchEvent(new Event(prefEvent));},[key]);
 return {collapsed,setCollapsed};
}
export function SidebarFrame({scope,className="",logoUrl,name,title,children}:{scope:Scope;className?:string;logoUrl?:string;name?:string;title:string;children:(state:{collapsed:boolean;expand:()=>void})=>ReactNode}){
 const {collapsed,setCollapsed}=useSidebarPreference(scope);
 const id=useId();
 return <aside className={"fx-v3-sidebar "+className} data-v3-sidebar={scope} data-collapsed={String(collapsed)} aria-label={title+" sidebar"}>
   <div className="fx-v3-sidebar-top"><div className="fx-v3-sidebar-logo"><Logo src={logoUrl} name={name}/></div>
     <button type="button" className="fx-v3-sidebar-toggle" aria-label={collapsed?"Expand sidebar":"Collapse sidebar"} aria-expanded={!collapsed} aria-controls={id} title={collapsed?"Expand sidebar":"Collapse sidebar"} onClick={()=>setCollapsed(!collapsed)}>{collapsed?<ChevronRight size={18} aria-hidden/>:<ChevronLeft size={18} aria-hidden/>}</button>
   </div>
   <div id={id} className="fx-v3-sidebar-scroll"><div className="fx-v3-sidebar-title">{title}</div>{children({collapsed,expand:()=>setCollapsed(false)})}</div>
 </aside>;
}
export function SidebarLink({href,label,icon,children,active=false,highlight=false,collapsed=false,badge,className="",onNavigate}:{href:string;label:string;icon?:string;children?:ReactNode;active?:boolean;highlight?:boolean;collapsed?:boolean;badge?:number;className?:string;onNavigate?:()=>void}){
 const Icon=ICONS[icon??"file"]??FileText;
 const [tip,setTip]=useState<{left:number;top:number}|null>(null);
 const id=useId();
 const show=(element:HTMLElement)=>{if(collapsed){const rect=element.getBoundingClientRect();setTip({left:rect.right+10,top:rect.top+rect.height/2});}};
 useEffect(()=>{if(!tip)return;const hide=()=>setTip(null);const escape=(e:KeyboardEvent)=>{if(e.key==="Escape")hide();};window.addEventListener("scroll",hide,true);window.addEventListener("resize",hide);document.addEventListener("keydown",escape);return()=>{window.removeEventListener("scroll",hide,true);window.removeEventListener("resize",hide);document.removeEventListener("keydown",escape);};},[tip]);
 return <><Link href={href} onClick={()=>{setTip(null);onNavigate?.();}} aria-current={active?"page":undefined} aria-label={label+(badge?" ("+badge+" unread)":"")} aria-describedby={collapsed&&tip?id:undefined} title={collapsed?label:undefined} className={"fx-v3-sidebar-link "+(highlight?"fx-v3-sidebar-highlight ":"")+className} onFocus={e=>show(e.currentTarget)} onBlur={()=>setTip(null)} onPointerEnter={e=>show(e.currentTarget)} onPointerLeave={()=>setTip(null)}>
   <Icon className="fx-v3-sidebar-icon" aria-hidden/><span className="fx-v3-sidebar-label">{label}</span>{badge?<span className="fx-v3-sidebar-badge">{badge>99?"99+":badge}</span>:null}{children}
 </Link>{collapsed&&tip&&createPortal(<span id={id} role="tooltip" className="fx-v3-sidebar-tooltip" style={{left:tip.left,top:tip.top}}>{label}</span>,document.body)}</>;
}
function MenuContents({items,label,collapsed=false,onNavigate,search}:{items:SidebarItem[];label:string;collapsed?:boolean;onNavigate?:()=>void;search:URLSearchParams}){
 const path=usePathname(),active=activeSidebarHref(path,search,items);
 return <nav aria-label={label} className="fx-v3-sidebar-menu">{groupSidebarItems(items).map(([group,entries])=><details key={group+path+search.toString()+String(collapsed)} className="fx-v3-sidebar-group" open>
   <summary><span>{group}</span><ChevronDown size={13} aria-hidden/></summary>
   <div className="fx-v3-sidebar-group-links">{entries.map(item=><SidebarLink key={item.href} {...item} active={active===item.href} collapsed={collapsed} onNavigate={onNavigate}/>)}</div>
 </details>)}</nav>;
}
function LiveMenu(props:Omit<Parameters<typeof MenuContents>[0],"search">){const search=useSearchParams();return <MenuContents {...props} search={search}/>;}
export function SidebarMenu(props:Omit<Parameters<typeof MenuContents>[0],"search">){return <Suspense fallback={<MenuContents {...props} search={new URLSearchParams()}/>}><LiveMenu {...props}/></Suspense>;}
