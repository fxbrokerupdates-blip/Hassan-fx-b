"use client";
import Link from "next/link";
import { createPortal } from "react-dom";
import { useMobileDrawer } from "@/components/layout/use-mobile-drawer";
import { usePathname, useSearchParams } from "next/navigation";
import { Suspense, useEffect, useRef, useState } from "react";
import {
  BarChart3, CalendarDays, Calculator, Users, Search, ArrowUpRight, Bell, Bookmark, Building2, FileText, Heart, History, Home, Image as ImageIcon, LayoutDashboard, LifeBuoy, LogOut, Menu,
  Newspaper, Settings, Shield, Sparkles, TrendingUp, User, Video, X,
} from "lucide-react";
import { Logo } from "@/components/layout/logo";
import { cn } from "@/lib/utils";

export interface ShellItem { href: string; label: string; icon: string; badge?: number }
const ICONS: Record<string, React.ComponentType<{ className?: string }>> = {
  market:BarChart3,calendar:CalendarDays,tools:Calculator,community:Users,dashboard: LayoutDashboard, broker: Building2, trading: TrendingUp, news: Newspaper, prompts: ImageIcon, scripts: Video,
  studio: Sparkles, brokers: Heart, saved: Bookmark, history: History, bell: Bell, user: User, settings: Settings,
  help: LifeBuoy, home: Home, file: FileText, shield: Shield,
};

function isActive(pathname: string, search: URLSearchParams, href: string) {
  const [p, q] = href.split("?");
  if (p === "/dashboard") return pathname === "/dashboard";
  if (pathname !== p && !pathname.startsWith(p + "/")) return false;
  if (!q) return true;
  const want = new URLSearchParams(q);
  return [...want.entries()].every(([k, v]) => (search.get(k) ?? "all") === v);
}

function Nav({ items, onNavigate, grouped=false }: { items: ShellItem[]; onNavigate?: () => void; grouped?:boolean }) {
  const pathname = usePathname();
  const sp = useSearchParams();
  const section=(it:ShellItem)=>{
    const path=it.href.split("?")[0];
    if(path==="/dashboard")return "Overview";
    if(["/dashboard/market-watch","/dashboard/calendar","/dashboard/tools","/dashboard/trader"].includes(path))return "Trading & markets";
    if(["/dashboard/broker-directory","/dashboard/brokers","/dashboard/ib"].includes(path))return "Brokers & partnerships";
    if(["/dashboard/news","/dashboard/prompts","/dashboard/scripts","/dashboard/studio","/dashboard/history","/dashboard/saved","/dashboard/community"].includes(path))return "News & resources";
    return "Account";
  };
  const groups=["Overview","Trading & markets","Brokers & partnerships","News & resources","Account"];
  const ordered=grouped?groups.flatMap(group=>items.filter(it=>section(it)===group)):items;
  return (
    <nav aria-label="Dashboard" className={cn("flex flex-col gap-0.5",grouped&&"fx-v3-member-nav")}>
      {ordered.map((it,index) => {
        const Icon = ICONS[it.icon] ?? FileText;
        const active = isActive(pathname, sp, it.href);
        return (
          <div className="fx-v3-member-nav-item" key={it.href}>
          {grouped&&(index===0||section(ordered[index-1])!==section(it))&&<p className="fx-v3-nav-caption">{section(it)}</p>}
          <Link href={it.href} onClick={onNavigate} aria-current={active ? "page" : undefined}
            className={cn("flex items-center gap-3 rounded-lg px-3 py-2 text-[15px] transition",
              active ? "bg-gold-500 font-semibold text-navy-950" : "text-white/85 hover:bg-white/5 hover:text-white")}>
            <Icon className="size-[18px] shrink-0" />
            <span className="flex-1">{it.label}</span>
            {it.badge ? <span className={cn("rounded-full px-1.5 text-[11px] font-bold", active ? "bg-navy-950 text-gold-400" : "bg-hot text-white")}>{it.badge > 99 ? "99+" : it.badge}</span> : null}
          </Link>
          </div>
        );
      })}
    </nav>
  );
}

export function Shell({ items, desktopItems, unread=0, allowSaved=true,allowNotifications=true,bottom, title, user, children, variant = "member", topLinks }: {
  items: ShellItem[]; desktopItems?:ShellItem[]; unread?:number;allowSaved?:boolean;allowNotifications?:boolean; bottom?: ShellItem[]; title: string; user: { name: string; email: string; isStaff: boolean };
  children: React.ReactNode; variant?: "member" | "admin"; topLinks?: React.ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const { dialogRef, triggerRef } = useMobileDrawer(open, setOpen);
  const profileRef = useRef<HTMLDetailsElement>(null);
  const pathname = usePathname();
  useEffect(() => {
    const profile = profileRef.current;
    if (profile) profile.open = false;
    const dismiss = (event: MouseEvent) => { if (profile && !profile.contains(event.target as Node)) profile.open = false; };
    const escape = (event: KeyboardEvent) => { if (event.key === "Escape" && profile?.open) { profile.open = false; profile.querySelector("summary")?.focus(); } };
    document.addEventListener("mousedown", dismiss);
    document.addEventListener("keydown", escape);
    return () => { document.removeEventListener("mousedown", dismiss); document.removeEventListener("keydown", escape); };
  }, [pathname]);
  return (
    <div className="min-h-screen bg-navy-950 lg:grid lg:grid-cols-[260px_1fr] fx-terminal-shell fx-member-shell">
      <aside className="fx-terminal-sidebar sticky top-0 hidden h-screen flex-col overflow-y-auto border-r border-white/10 bg-navy-900 p-4 scrollbar-thin lg:flex">
        <Logo className="mb-2" />
        <p className="mb-4 px-1 text-[11px] font-semibold uppercase tracking-widest text-gold-400">{variant === "admin" ? "Admin Panel" : "Member Area"}</p>
        <Suspense><Nav items={desktopItems??items} grouped /></Suspense>
        <div className="fx-member-access"><Shield size={19}/><strong>Member Workspace</strong><p>Market research, content and trading tools.</p><Link href="/dashboard/settings">Manage preferences <ArrowUpRight size={13}/></Link></div>
        <div className="mt-auto border-t border-white/10 pt-3">
          {user.isStaff && variant === "member" && (
            <Link href="/admin" className="flex items-center gap-3 rounded-lg px-3 py-2 text-[15px] text-white/85 hover:bg-white/5"><Shield className="size-[18px]" />Admin Panel</Link>
          )}
          {variant === "admin" && (
            <Link href="/dashboard" className="flex items-center gap-3 rounded-lg px-3 py-2 text-[15px] text-white/85 hover:bg-white/5"><LayoutDashboard className="size-[18px]" />Member Dashboard</Link>
          )}
          <form action="/auth/signout" method="post">
            <button className="flex w-full items-center gap-3 rounded-lg px-3 py-2 text-left text-[15px] text-white/85 hover:bg-white/5"><LogOut className="size-[18px]" />Logout</button>
          </form>
        </div>
      </aside>

      <div className="min-w-0">
        <header className="fx-terminal-topbar sticky top-0 z-40 flex h-14 items-center gap-3 border-b border-white/10 bg-navy-900/95 px-4 backdrop-blur lg:px-8">
          <button ref={triggerRef} type="button" className="grid min-h-11 min-w-11 place-items-center lg:hidden" aria-label="Open menu" aria-expanded={open} aria-controls="member-mobile-menu" onClick={() => setOpen(true)}><Menu className="size-6" /></button>
          <h1 className="fx-terminal-top-title truncate font-display text-lg font-bold">{title}</h1><form action="/search" className="fx-terminal-global-search" role="search"><Search size={17}/><input name="q" maxLength={120} aria-label="Search website" placeholder="Search brokers, news, markets, tools…"/><button type="submit">Search</button></form><div className="fx-terminal-top-links">{allowSaved&&<Link href="/dashboard/saved" aria-label="Saved content"><Bookmark size={19}/></Link>}{allowNotifications&&<Link href="/dashboard/notifications" aria-label="Notifications"><Bell size={19}/>{unread>0&&<span>{Math.min(unread,99)}</span>}</Link>}</div>
          <div className="ml-auto flex items-center gap-3">
            {topLinks}
            <Link href="/" className="hidden text-sm text-white/70 hover:text-gold-400 sm:inline">View website</Link>
            <span className="fx-member-mobile-identity hidden text-right text-xs leading-4 sm:block">
              <span className="block font-semibold">{user.name}</span>
              <span className="block text-muted">{user.email}</span>
            </span>
            <span className="fx-member-mobile-identity grid size-8 place-items-center rounded-full bg-gold-500 font-bold text-navy-950">{user.name.slice(0, 1).toUpperCase()}</span>
            <details ref={profileRef} className="fx-member-profile-menu"><summary aria-label="Account menu"><span className="fx-member-profile-avatar" aria-hidden="true">{user.name.slice(0, 1).toUpperCase() || "U"}</span><span className="fx-member-profile-name">{user.name || "Member"}</span><span aria-hidden="true">▾</span></summary><div className="fx-member-profile-dropdown"><div className="fx-member-profile-identity"><strong>{user.name}</strong><small>{user.email}</small></div><Link href="/dashboard/profile" onClick={() => { if (profileRef.current) profileRef.current.open = false; }}><User size={16}/> My profile</Link><Link href="/dashboard/settings" onClick={() => { if (profileRef.current) profileRef.current.open = false; }}><Settings size={16}/> Settings</Link>{user.isStaff && <Link href="/admin"><Shield size={16}/> Admin panel</Link>}<form action="/auth/signout" method="post"><button type="submit"><LogOut size={16}/> Sign out</button></form></div></details>
          </div>
        </header>
        <main id="main" className="fx-terminal-main px-4 pb-24 pt-6 lg:px-8 lg:pb-10">{children}</main>
      </div>

      {bottom && (
        <nav aria-label="Quick navigation" className="fx-member-quick-nav fixed inset-x-0 bottom-0 z-40 grid grid-cols-5 border-t border-white/10 bg-navy-900/98 pb-[env(safe-area-inset-bottom)] lg:hidden">
          {bottom.map((it) => {
            const Icon = ICONS[it.icon] ?? FileText;
            const path = it.href.split("?")[0];
            const active = pathname === path || (path !== "/dashboard" && pathname.startsWith(path + "/"));
            return (
              <Link key={it.href} href={it.href} aria-current={active ? "page" : undefined} className={cn("flex min-h-12 flex-col items-center justify-center gap-0.5 py-2 text-[11px]", active ? "font-semibold text-gold-400" : "text-white/80 hover:text-gold-400")}>
                <Icon className="size-5" />{it.label}
              </Link>
            );
          })}
        </nav>
      )}

      {open && createPortal(
        <div ref={dialogRef} id="member-mobile-menu" className="fixed inset-0 z-50 lg:hidden" role="dialog" aria-modal="true" aria-label="Member menu">
          <button tabIndex={-1} aria-label="Dismiss menu backdrop" className="absolute inset-0 bg-black/60" onClick={() => setOpen(false)} />
          <div className="absolute left-0 top-0 h-full w-[82%] max-w-xs overflow-y-auto bg-navy-900 p-4">
            <div className="mb-4 flex items-center justify-between"><Logo className="min-w-0 shrink" /><button type="button" data-drawer-initial-focus className="grid min-h-11 min-w-11 shrink-0 place-items-center" onClick={() => setOpen(false)} aria-label="Close menu"><X className="size-6" /></button></div>
            <form action="/search" role="search" className="mb-4 flex gap-2"><input name="q" aria-label="Search website" className="input min-w-0 flex-1" placeholder="Search…" maxLength={120} required/><button type="submit" className="btn-gold px-3" aria-label="Submit search"><Search className="size-5"/></button></form>
            <Suspense><Nav items={items} onNavigate={() => setOpen(false)} /></Suspense>
            <form action="/auth/signout" method="post" className="mt-4 border-t border-white/10 pt-3">
              <button className="flex w-full items-center gap-3 rounded-lg px-3 py-2 text-left text-white/85"><LogOut className="size-[18px]" />Logout</button>
            </form>
          </div>
        </div>, document.body
      )}
    </div>
  );
}
