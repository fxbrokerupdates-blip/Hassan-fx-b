import type { Metadata } from "next";
import { configuredGoogleOAuthOrigin } from "@/lib/security/google-oauth";
import { beginGoogleLogin } from "../google-action";
import Link from "next/link";
import { LoginForm } from "./login-form";
import { safeNextPath } from "@/lib/utils";

export const metadata: Metadata = { title: "Login", robots: { index: false, follow: false } };

export default async function LoginPage({ searchParams }: { searchParams: Promise<{ next?: string; error?: string }> }) {
  const sp = await searchParams;
  const next = sp.next ? safeNextPath(sp.next) : undefined;
  return <><LoginForm next={next} notice={sp.error==="google_unavailable"?"Google login is unavailable for this account. Please use your registered email and password.":sp.error?"That sign-in link was invalid or expired. Please log in.":undefined}/>{configuredGoogleOAuthOrigin()&&<form action={beginGoogleLogin} className="card-navy space-y-3 p-6"><input type="hidden" name="next" value={next??""}/><button className="btn-outline w-full h-11" type="submit">Continue with Google</button><p className="text-sm text-white/70">For existing registered accounts. New users must <Link href="/signup" className="underline">create an account</Link> and accept the terms first.</p></form>}</>;
}
