"use client";
import { useEffect, useRef } from "react";

// Shared mobile-only dialog behavior. Portals keep drawers outside sticky
// header/backdrop-filter containing blocks.
export function useMobileDrawer(open: boolean, setOpen: (open: boolean) => void) {
  const dialogRef = useRef<HTMLDivElement>(null);
  const triggerRef = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!open) return;
    const dialog = dialogRef.current;
    if (!dialog) return;
    const trigger = triggerRef.current;
    const media = window.matchMedia("(min-width: 1024px)");
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const focusable = () => Array.from(dialog.querySelectorAll<HTMLElement>(
      'a[href],button,input,select,textarea,[tabindex]'
    )).filter(el => el.tabIndex >= 0 && !el.matches(":disabled") && el.getClientRects().length > 0);
    (dialog.querySelector<HTMLElement>("[data-drawer-initial-focus]") ?? focusable()[0])?.focus();
    const keydown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        event.preventDefault();
        setOpen(false);
      } else if (event.key === "Tab") {
        const elements = focusable();
        const first = elements[0], last = elements[elements.length - 1];
        if (!first || !last) { event.preventDefault(); return; }
        const active = document.activeElement;
        if (!dialog.contains(active) || (event.shiftKey && active === first) || (!event.shiftKey && active === last)) {
          event.preventDefault();
          (event.shiftKey ? last : first).focus();
        }
      }
    };
    const resize = () => { if (media.matches) setOpen(false); };
    document.addEventListener("keydown", keydown);
    media.addEventListener("change", resize);
    resize();
    return () => {
      document.body.style.overflow = previousOverflow;
      document.removeEventListener("keydown", keydown);
      media.removeEventListener("change", resize);
      if (trigger?.isConnected && trigger.getClientRects().length) trigger.focus();
    };
  }, [open, setOpen]);
  return { dialogRef, triggerRef };
}
