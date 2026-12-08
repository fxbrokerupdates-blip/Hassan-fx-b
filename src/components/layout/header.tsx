"use client";
import Link from "next/link";
import { createPortal } from "react-dom";
import { usePathname,useRouter } from "next/navigation";
import { useEffect,useMemo,useRef,useState } from "react";
import { Bell,ChevronDown,LayoutDashboard,LogOut,Menu,Search,Shield,Star,User,X } from "lucide-react";
import { Logo } from "@/components/layout/logo";
import { useMobileDrawer } from "@/components/layout/use-mobile-drawer";
import { activeNavigationGroup,activeNavigationHref,buildPublicNavigation,type NavigationLink } from "@/lib/public-navigation";
import type { NavItem } from "@/types/db";

export interface HeaderViewer {name:string;isStaff:boolean;unread:number}

export function Header({nav,logoUrl,siteName,flags={}}:{nav:NavItem[];logoUrl:string;siteName:string;premium?:boolean;flags?:Record<string,boolean>}) {
  const pathname=usePathname(),router=useRouter();
  const {groups,more}=useMemo(()=>buildPublicNavigation(nav,flags),[nav,flags]);
  const active=activeNavigationGroup(pathname,groups);
  const activeMore=active?undefined:activeNavigationHref(pathname,more);
  const activeLabel=groups.find(g=>g.key===active)?.label;
  const [viewer,setViewer]=useState<HeaderViewer|null>(null);
  const [open,setOpen]=useState(false);
  const [popup,setPopup]=useState<string|null>(null);
  const {dialogRef,triggerRef}=useMobileDrawer(open,setOpen);
  const headerRef=useRef<HTMLElement>(null);
  const popupRef=useRef<string|null>(null);
  const navigate=()=>{setPopup(null);setOpen(false);};
  function toggle(key:string){setPopup(old=>old===key?null:key);}
  useEffect(()=>{popupRef.current=popup;},[popup]);
  useEffect(()=>{
    let alive=true;
    fetch("/api/me",{cache:"no-store"}).then(r=>r.ok?r.json():null)
      .then(d=>{if(alive)setViewer(d?.user?d.user as HeaderViewer:null);}).catch(()=>undefined);
    return ()=>{alive=false;};
  },[pathname]);
  useEffect(()=>{
    const outside=(event:PointerEvent)=>{
      const key=popupRef.current;
      if(!key)return;
      const target=event.target as Element|null;
      if(!target?.closest?.('[data-v3-popup="'+key+'"]'))setPopup(null);
    };
    const escape=(event:KeyboardEvent)=>{
      if(event.key!=="Escape"||!popupRef.current)return;
      const key=popupRef.current;
      event.preventDefault();
      headerRef.current?.querySelector<HTMLElement>('[data-v3-trigger="'+key+'"]')?.focus();
      setPopup(null);
    };
    document.addEventListener("pointerdown",outside);
    document.addEventListener("keydown",escape);
    return ()=>{document.removeEventListener("pointerdown",outside);document.removeEventListener("keydown",escape);};
  },[]);
  function onSearch(e:React.FormEvent<HTMLFormElement>){
    e.preventDefault();
    const q=new FormData(e.currentTarget).get("q")?.toString().trim();
    if(q){navigate();router.push("/search?q="+encodeURIComponent(q));}
  }
  const secondary=(items:NavigationLink[])=>items.map(item=><Link key={item.href} href={item.href} onClick={navigate}>{item.label}</Link>);
  const accountLinks=viewer?<><Link href="/dashboard" onClick={navigate}><LayoutDashboard size={16}/>Dashboard</Link><Link href="/dashboard/profile" onClick={navigate}><User size={16}/>My Profile</Link>{viewer.isStaff&&<Link href="/admin" onClick={navigate}><Shield size={16}/>Admin Panel</Link>}<form action="/auth/signout" method="post"><button type="submit"><LogOut size={16}/>Logout</button></form></>:<><Link href="/login" onClick={navigate}>Login</Link><Link href="/signup" onClick={navigate}>Sign Up</Link></>;
  return <header ref={headerRef} className="fx-pro-header fx-v3-header" data-v3-header>
    <div className="fx-v3-header-inner">
      <Logo src={logoUrl} name={siteName} priority className="fx-v3-brand"/>
      <nav className="fx-v3-main-nav" aria-label="Main desktop navigation">
        <div className="fx-v3-primary-links">
          {groups.map(g=><div key={g.key} className="fx-v3-nav-group" data-v3-popup={g.key}>
            <Link href={g.href} onClick={navigate} data-nav-primary={g.key} aria-current={active===g.key?"page":undefined}>{g.label}</Link>
            {g.links.length>0&&<><button type="button" className="fx-v3-chevron" data-v3-trigger={g.key} aria-label={g.label+" submenu"} aria-expanded={popup===g.key} aria-controls={"v3-menu-"+g.key} onClick={()=>toggle(g.key)}><ChevronDown size={13} aria-hidden/></button>
              {popup===g.key&&<div className="fx-v3-menu" id={"v3-menu-"+g.key}>{secondary(g.links)}</div>}</>}
          </div>)}
        </div>
        <div className="fx-v3-more" data-v3-popup="more">
          <button type="button" data-v3-trigger="more" aria-label="More resources" aria-expanded={popup==="more"} aria-controls="v3-menu-more" className={activeMore?"fx-v3-more-active":""} onClick={()=>toggle("more")}>
            <span className="fx-v3-more-wide">More</span><span className="fx-v3-more-compact">Browse{activeLabel?" · "+activeLabel:""}</span><ChevronDown size={13} aria-hidden/>
          </button>
          {popup==="more"&&<div id="v3-menu-more" className="fx-v3-menu fx-v3-more-panel">
            <div className="fx-v3-overflow-groups">{groups.map(g=><details key={g.key} open={active===g.key||undefined}><summary>{g.label}</summary><Link href={g.href} data-nav-overflow={g.key} aria-current={active===g.key?"page":undefined} onClick={navigate}>{g.label}</Link>{secondary(g.links)}</details>)}</div>
            <div className="fx-v3-more-links">{more.map(item=><Link key={item.href} href={item.href} aria-current={activeMore===item.href?"page":undefined} onClick={navigate}>{item.label}</Link>)}</div>
          </div>}
        </div>
      </nav>
      <form onSubmit={onSearch} role="search" className="fx-pro-header-search fx-v3-search-inline"><Search size={15} aria-hidden/><input name="q" aria-label="Search the website" placeholder="Search website" maxLength={120}/><button type="submit">Search</button></form>
      <div className="fx-v3-search-mobile" data-v3-popup="search">
        <button type="button" className="fx-v3-icon-button" data-v3-trigger="search" aria-label="Search" aria-expanded={popup==="search"} aria-controls="v3-menu-search" onClick={()=>toggle("search")}><Search size={19} aria-hidden/></button>
        {popup==="search"&&<form id="v3-menu-search" onSubmit={onSearch} role="search" className="fx-v3-menu fx-v3-search-popover"><input name="q" aria-label="Search news" placeholder="Search website" maxLength={120} autoFocus/><button type="submit">Search</button></form>}
      </div>
      <Link className="fx-v3-reference-watchlist" href="/dashboard/trader#watchlist" aria-label="Watchlist" onClick={navigate}><Star size={16} aria-hidden/><span>Watchlist</span></Link>
      <div className="fx-v3-account-slot">
        {viewer?<>{flags.notifications!==false&&<Link className="fx-v3-icon-button fx-v3-notification" href="/dashboard/notifications" aria-label={"Notifications"+(viewer.unread?", "+viewer.unread+" unread":"")} onClick={navigate}><Bell size={18} aria-hidden/>{viewer.unread>0&&<span>{Math.min(viewer.unread,99)}{viewer.unread>99?"+":""}</span>}</Link>}
          <div className="fx-v3-account" data-v3-popup="account"><button type="button" data-v3-trigger="account" aria-label="Account menu" aria-expanded={popup==="account"} aria-controls="v3-menu-account" onClick={()=>toggle("account")}><span className="fx-v3-avatar">{viewer.name.slice(0,1).toUpperCase()||"U"}</span><span className="fx-v3-account-name">{viewer.name.split(" ")[0]||"Account"}</span><ChevronDown size={13} aria-hidden/></button>{popup==="account"&&<div className="fx-v3-menu fx-v3-account-panel" id="v3-menu-account">{accountLinks}</div>}</div></>:<><Link href="/login" onClick={navigate} className="fx-v3-login">Login</Link><Link href="/signup" onClick={navigate} className="fx-v3-signup">Sign Up</Link></>}
      </div>
      <button ref={triggerRef} type="button" className="fx-v3-icon-button fx-v3-drawer-trigger" aria-label="Open menu" aria-expanded={open} aria-controls="public-mobile-menu" onClick={()=>{setPopup(null);setOpen(true);}}><Menu size={23} aria-hidden/></button>
    </div>
    {open&&createPortal(<div ref={dialogRef} id="public-mobile-menu" className="fixed inset-0 z-[60] lg:hidden" role="dialog" aria-modal="true" aria-label="Menu">
      <button tabIndex={-1} aria-label="Dismiss menu backdrop" className="absolute inset-0 bg-black/60" onClick={()=>setOpen(false)}/>
      <div className="fx-v3-drawer">
        <div className="fx-v3-drawer-heading"><Logo src={logoUrl} name={siteName}/><button data-drawer-initial-focus type="button" aria-label="Close menu" className="fx-v3-icon-button" onClick={()=>setOpen(false)}><X size={23} aria-hidden/></button></div>
        <form onSubmit={onSearch} className="fx-v3-drawer-search"><input name="q" aria-label="Search news" placeholder="Search website" maxLength={120}/><button type="submit" aria-label="Submit search"><Search size={19} aria-hidden/></button></form>
        <nav aria-label="Mobile">{groups.map(g=><div className="fx-v3-drawer-row" key={g.key}><Link data-nav-mobile={g.key} href={g.href} aria-current={active===g.key?"page":undefined} onClick={navigate}>{g.label}</Link>{g.links.length>0&&<details><summary aria-label={g.label+" subpages"}><ChevronDown size={17} aria-hidden/></summary><div>{secondary(g.links)}</div></details>}</div>)}
        <details className="fx-v3-drawer-more"><summary>More resources</summary>{secondary(more)}</details></nav>
        <div className="fx-v3-drawer-account">{accountLinks}</div>
      </div>
    </div>,document.body)}
  </header>;
}
