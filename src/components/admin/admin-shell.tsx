"use client";
import Link from "next/link";
import { useState } from "react";
import { createPortal } from "react-dom";
import { useMobileDrawer } from "@/components/layout/use-mobile-drawer";
import { SidebarFrame,SidebarLink,SidebarMenu } from "@/components/layout/premium-sidebar";
import {LogOut,Menu,Shield,X} from "lucide-react";
import { Logo } from "@/components/layout/logo";

type Item = {href:string;label:string;icon:string;group:string};

export function AdminShell({ items, user, children }: { items: Item[]; user: { name: string; email: string; roles: string[] }; children: React.ReactNode }) {
  const [open, setOpen] = useState(false);
  const {dialogRef,triggerRef}=useMobileDrawer(open,setOpen);
  const role = user.roles.find((r) => r !== "member")?.replace(/_/g, " ") ?? "staff";
  return (
    <div className="min-h-screen bg-navy-950 lg:grid lg:grid-cols-[250px_1fr] fx-terminal-shell fx-admin-shell">
      <SidebarFrame scope="admin" className="fx-terminal-sidebar" title="Admin panel">{({collapsed})=><>
        <SidebarMenu items={items} label="Admin" collapsed={collapsed}/>
        <div className="fx-v3-sidebar-footer"><SidebarLink href="/dashboard" label="Member dashboard" icon="dashboard" collapsed={collapsed}/><form action="/auth/signout" method="post"><button className="fx-v3-sidebar-link" type="submit" aria-label="Logout" title="Logout"><LogOut className="fx-v3-sidebar-icon" aria-hidden/><span className="fx-v3-sidebar-label">Logout</span></button></form></div>
      </>}</SidebarFrame>
      <div className="min-w-0">
        <header className="fx-terminal-topbar sticky top-0 z-40 flex h-14 items-center gap-3 border-b border-white/10 bg-navy-900/95 px-4 backdrop-blur lg:px-8">
          <button ref={triggerRef} type="button" className="grid min-h-11 min-w-11 place-items-center lg:hidden" aria-label="Open admin menu" aria-expanded={open} aria-controls="admin-mobile-menu" onClick={() => setOpen(true)}><Menu className="size-6" /></button>
          <span className="font-display font-bold">FX Broker Updates <span className="gold-text">Admin</span></span><div className="fx-admin-top-label"><Shield size={15}/> Administration workspace</div>
          <div className="ml-auto flex items-center gap-3 text-xs">
            <Link href="/" target="_blank" className="hidden text-white/70 hover:text-gold-400 sm:inline">View site ↗</Link>
            <span className="hidden text-right leading-4 sm:block"><span className="block font-semibold">{user.name}</span><span className="capitalize text-muted">{role}</span></span>
            <span className="grid size-8 place-items-center rounded-full bg-gold-500 font-bold text-navy-950">{user.name.slice(0, 1).toUpperCase()}</span>
          </div>
        </header>
        <main id="main" className="fx-terminal-main px-4 py-6 lg:px-8">{children}</main>
      </div>
      {open&&createPortal(<div ref={dialogRef} id="admin-mobile-menu" className="fixed inset-0 z-[60] lg:hidden" role="dialog" aria-modal="true" aria-label="Admin menu">
        <button tabIndex={-1} aria-label="Dismiss menu backdrop" className="absolute inset-0 bg-black/60" onClick={()=>setOpen(false)}/>
        <div className="fx-v3-workspace-drawer absolute left-0 top-0 h-full w-[84%] max-w-xs overflow-y-auto bg-navy-900 p-3">
          <div className="mb-3 flex items-center justify-between gap-2"><Logo className="min-w-0 shrink"/><button type="button" data-drawer-initial-focus className="grid min-h-11 min-w-11 shrink-0 place-items-center" aria-label="Close menu" onClick={()=>setOpen(false)}><X className="size-6"/></button></div>
          <SidebarMenu items={items} label="Admin" onNavigate={()=>setOpen(false)}/>
          <div className="fx-v3-sidebar-footer"><SidebarLink href="/dashboard" label="Member dashboard" icon="dashboard" onNavigate={()=>setOpen(false)}/><form action="/auth/signout" method="post"><button type="submit" className="fx-v3-sidebar-link" aria-label="Logout"><LogOut className="fx-v3-sidebar-icon" aria-hidden/><span className="fx-v3-sidebar-label">Logout</span></button></form></div>
        </div>
      </div>,document.body)}
    </div>
  );
}
