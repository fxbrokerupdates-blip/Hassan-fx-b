import { z } from "zod";
import { createSupabaseServer } from "@/lib/supabase/server";
import { getViewerId } from "@/lib/auth-lite";
import {rateLimit} from "@/lib/security/rate-limit";
import { error, json, parseBody, sameOrigin } from "@/lib/security/http";

const Body = z.object({ broker_id: z.string().uuid(), notify: z.boolean().optional() });

export async function GET(req: Request) {
  const userId = await getViewerId();
  const id = new URL(req.url).searchParams.get("broker_id") ?? "";
  if (!userId || !z.string().uuid().safeParse(id).success) return json({ following: false });
  const supabase = await createSupabaseServer();
  const { data, error: lookup } = await supabase.from("favourite_brokers").select("notify").eq("user_id", userId).eq("broker_id", id).maybeSingle();
  if (lookup) return error("Could not load follow status",500);
  return json({ following: Boolean(data), notify: data?.notify ?? false });
}

export async function POST(req: Request) {
  if (!sameOrigin(req)) return error("Forbidden", 403);
  const userId = await getViewerId();
  if (!userId) return error("Please log in", 401);
  if(!await rateLimit(`follow:${userId}`,60,60))return error("Too many follow requests",429);
  const { data, error: err } = await parseBody(req, Body, 1_000);
  if (!data) return error(err ?? "Invalid input");
  const supabase = await createSupabaseServer();
  const [profile,broker] = await Promise.all([
    supabase.from("profiles").select("status").eq("id",userId).maybeSingle(),
    supabase.from("brokers").select("id").eq("id",data.broker_id).eq("status","active").eq("is_sample",false).maybeSingle(),
  ]);
  if(profile.error||broker.error) return error("Could not check follow eligibility",500);
  if(profile.data?.status!=="active") return error("Active account required",403);
  if(!broker.data) return error("Broker not available",404);
  const { error: dbErr } = await supabase.from("favourite_brokers")
    .upsert({ user_id: userId, broker_id: data.broker_id, notify: data.notify ?? true }, { onConflict: "user_id,broker_id" });
  if (dbErr) return error("Could not follow broker", 500);
  return json({ ok: true });
}

export async function DELETE(req: Request) {
  if (!sameOrigin(req)) return error("Forbidden", 403);
  const userId = await getViewerId();
  if (!userId) return error("Please log in", 401);
  if(!await rateLimit(`follow:${userId}`,60,60))return error("Too many follow requests",429);
  const { data, error: err } = await parseBody(req, Body, 1_000);
  if (!data) return error(err ?? "Invalid input");
  const supabase = await createSupabaseServer();
  const {error:failure} = await supabase.from("favourite_brokers").delete().eq("user_id", userId).eq("broker_id", data.broker_id);
  if(failure) return error("Could not unfollow broker",500);
  return json({ ok: true });
}
