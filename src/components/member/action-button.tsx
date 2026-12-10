"use client";
import { useState,useTransition } from "react";
import { cn } from "@/lib/utils";

/** Runs a server action with an optional confirmation prompt. */
export function ActionButton({ action, confirmText, children, className, title }: {
  action: () => Promise<unknown>; confirmText?: string; children: React.ReactNode; className?: string; title?: string;
}) {
  const [pending, start] = useTransition();const [error,setError]=useState("");
  return (
    <span className="inline-flex flex-col"><button type="button" title={title} aria-label={title} disabled={pending}
      onClick={() => { if (confirmText && !confirm(confirmText)) return; start(async () => {setError("");try{const result=await action();if(result&&typeof result==="object"&&"error" in result&&typeof result.error==="string")setError(result.error);}catch{setError("Action could not be completed.");}}); }}
      className={cn(className, pending && "opacity-60")}>
      {children}
    </button>{error&&<span role="alert" className="text-xs text-red-300">{error}</span>}</span>
  );
}
