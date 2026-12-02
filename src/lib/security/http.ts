import "server-only";
import { NextResponse } from "next/server";
import type { ZodType } from "zod";
import {parseBoundedBody} from "@/lib/security/body";

export const json = (data: unknown, status = 200, headers?: Record<string, string>) =>
  NextResponse.json(data, { status, headers: { "Cache-Control": "private, no-store", ...headers } });

export const error = (message: string, status = 400) => json({ error: message }, status);

/** Rejects cross-site browser POSTs (CSRF defence for cookie-authenticated JSON APIs). */
export function sameOrigin(req: Request): boolean {
  const origin = req.headers.get("origin");
  if (!origin) return true; // non-browser clients / sendBeacon without Origin
  try {
    const supplied=new URL(origin),request=new URL(req.url);
    if(!["http:","https:"].includes(supplied.protocol)||supplied.username||supplied.password||supplied.pathname!=="/"||supplied.search||supplied.hash)return false;
    if(supplied.origin===request.origin)return true;
    // Vercel forwards HTTPS host/proto; never accept a different protocol or an arbitrary forwarded host.
    const forwardedHost=req.headers.get("x-forwarded-host"),forwardedProto=req.headers.get("x-forwarded-proto");
    const configured=process.env.NEXT_PUBLIC_SITE_URL;
    if(!configured||!forwardedHost||!forwardedProto)return false;
    const trusted=new URL(configured);
    return supplied.origin===trusted.origin&&supplied.host===forwardedHost&&supplied.protocol===forwardedProto+":";
  } catch {
    return false;
  }
}

export async function parseBody<T>(req: Request, schema: ZodType<T>, maxBytes = 64_000): Promise<{ data?: T; error?: string }> {
  return parseBoundedBody(req,schema,maxBytes);
}
