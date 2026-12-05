"use client";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { markNotificationAction } from "@/app/dashboard/actions";
import { track } from "@/lib/analytics/client";

export function NotificationLink({ id, href, title }: { id: string; href: string | null; title: string }) {
  const router = useRouter();const [error,setError]=useState("");
  const safe = href && href.startsWith("/") && !href.startsWith("//") && !/[\\\u0000-\u0020]/.test(href) ? href : null;
  return (
    <span className="block"><button type="button" className="text-left font-semibold hover:text-gold-400"
      onClick={async () => {
        track("notification_open", { content_type: "notification", content_id: id });
        setError("");try{const result=await markNotificationAction(id, true);if(result.error){setError(result.error);return;}}catch{setError("Could not open notification.");return;}
        if (safe) router.push(safe); else router.refresh();
      }}>
      {title}
    </button>{error&&<span role="alert" className="block text-xs text-red-300">{error}</span>}</span>
  );
}
