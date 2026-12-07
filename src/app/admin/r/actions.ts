"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { RESOURCES, PK } from "@/lib/admin/resources";
import { buildRecord } from "@/lib/admin/validate";
import {hasRecordedLicenseCheck} from "@/lib/data/broker-license-rules";
import {hasPromotionEvidence,isPublicOfferEvidence} from "@/lib/data/broker-promotion-rules";
import {profileFacts} from "@/lib/data/broker-profile-facts";
import {safeCardImage} from "@/lib/home-card-policy";
import { assertPermission } from "@/lib/auth";
import { createSupabaseServer } from "@/lib/supabase/server";
import { audit, diffKeys } from "@/lib/admin/audit";
import { readingMinutes, slugify } from "@/lib/utils";
import { createNotification } from "@/lib/admin/notify";
import { collectedReviewError } from "@/lib/news/editorial-review";

export interface SaveState { ok?: boolean; error?: string; errors?: Record<string, string>; message?: string }

function friendly(e: { message?: string; code?: string } | null): string {
  if (!e) return "Unknown error";
  if (e.code === "42501" || /permission/i.test(e.message ?? "")) return e.message?.includes("news.publish") ? "You don't have permission to publish or schedule news." : "You don't have permission for this action.";
  if (e.code === "23505") return "A record with the same unique value (e.g. slug) already exists.";
  if (e.code === "23514") return `Validation failed: ${e.message}`;
  if (e.code === "23503") return "This record is referenced by other data and cannot be changed this way.";
  return e.message ?? "Database error";
}

async function syncTags(articleId: string, tags: string[]) {
  const supabase = await createSupabaseServer();
  await supabase.from("news_article_tags").delete().eq("article_id", articleId);
  for (const name of tags.slice(0, 20)) {
    const slug = slugify(name, 80);
    if (!slug) continue;
    const { data: tag } = await supabase.from("news_tags").upsert({ slug, name }, { onConflict: "slug" }).select("id").single();
    if (tag) await supabase.from("news_article_tags").insert({ article_id: articleId, tag_id: tag.id });
  }
}

export async function saveResourceAction(key: string, id: string | null, _: SaveState, fd: FormData): Promise<SaveState> {
  const resource = RESOURCES[key];
  if (!resource) return { error: "Unknown resource" };
  const viewer = await assertPermission(resource.permission);
  const isNew = !id;
  if (isNew && resource.canCreate === false) return { error: "Records of this type cannot be created here." };
  const { values, extras, errors } = buildRecord(resource, fd, isNew);
  if (Object.keys(errors).length) return { error: "Please fix the highlighted fields.", errors };

  if(resource.table==="brokers"){
    if(values.website_url&&!isPublicOfferEvidence(String(values.website_url)))return {error:"Broker website must be a non-placeholder HTTPS URL without credentials."};
    if(values.logo_url&&!safeCardImage(values.logo_url))return {error:"Use an approved local image or configured public media storage URL."};
    if(profileFacts(values.profile_facts)===null)return {error:"Invalid profile evidence: use scoped facts, safe official-source URLs, valid dates and no private notes."};
    if(values.last_verified_at&&Date.parse(String(values.last_verified_at))>Date.now())return {error:"Profile verification date cannot be in the future."};
    if(values.founded_year!=null&&(!Number.isInteger(Number(values.founded_year))||Number(values.founded_year)>new Date().getUTCFullYear()))return {error:"Enter a valid founding year."};
  }
  if(resource.table==="broker_regulations" && values.status==="verified" && !hasRecordedLicenseCheck({status:"verified",regulator:String(values.regulator??""),legal_entity:String(values.legal_entity??""),license_number:String(values.license_number??""),jurisdiction:String(values.jurisdiction??""),verification_url:String(values.verification_url??""),verified_at:String(values.verified_at??"")})) return {error:"Verified records require the exact legal entity, regulator, licence number, jurisdiction, non-placeholder HTTPS source and a valid past check date."};
  if(resource.table==="broker_promotions" && (values.status==="active"||(values.status==="draft"&&values.is_verified)) && !hasPromotionEvidence({is_verified:values.is_verified===true,source_url:String(values.source_url??""),terms_url:String(values.terms_url??""),starts_at:String(values.starts_at??""),ends_at:String(values.ends_at??""),legal_entity:String(values.legal_entity??""),eligible_regions:String(values.eligible_regions??""),checked_at:String(values.checked_at??""),public_listing_permitted:values.public_listing_permitted===true})) return {error:"Active or verified offers require exact entity, eligibility, public listing permission, dated verification, HTTPS evidence and ordered dates."};
  const supabase = await createSupabaseServer();
  const pk = PK[resource.table] ?? "id";
  if (resource.table === "news_articles") {
    if (!values.reading_minutes) values.reading_minutes = readingMinutes(`${values.summary ?? ""} ${values.content ?? ""}`);
    if (isNew) values.author_id = viewer.id;
    if (values.status === "scheduled" && (!values.scheduled_at || !Number.isFinite(Date.parse(String(values.scheduled_at))) || Date.parse(String(values.scheduled_at)) <= Date.now())) return { error: "Choose a future schedule time (UTC).", errors: { scheduled_at: "A future UTC time is required when scheduling" } };
  }
  if ((resource.table === "banner_prompts" || resource.table === "video_scripts") && isNew) values.created_by = viewer.id;
  if (resource.table === "navigation_items" && values.parent_id === id) return { error: "An item cannot be its own parent." };

  let before: Record<string, unknown> | null = null;
  let savedId = id;
  if (isNew) {
    const { data, error } = await supabase.from(resource.table).insert(values).select(pk).single();
    if (error) return { error: friendly(error) };
    savedId = String((data as unknown as Record<string, unknown>)[pk]);
  } else {
    const { data: prev } = await supabase.from(resource.table).select("*").eq(pk, id).maybeSingle();
    before = prev;
    if (!before) return {error:"Record unavailable."};
    if (resource.table === "news_articles" && before.source_id) {
      const {data: source, error: sourceError} = await supabase.from("news_sources").select("collection_permitted").eq("id", String(before.source_id)).maybeSingle();
      const issue = collectedReviewError(before, {...before,...values}, fd.get("_source_accuracy_confirmed")==="on" && fd.get("_source_rights_confirmed")==="on", !sourceError && source?.collection_permitted===true);
      if (issue) return {error:issue};
    }
    if(resource.table==="news_articles"&&before.source_id&&["published","scheduled","rejected"].includes(String(values.status))){
      const {data: reviewed,error}=await supabase.rpc("review_collected_article",{p_id:id,p_changes:values,p_accuracy:fd.get("_source_accuracy_confirmed")==="on",p_rights:fd.get("_source_rights_confirmed")==="on"});
      if(error||reviewed!==id)return {error:error?friendly(error):"Editorial review was not recorded."};
    }else{
      const { data: changed, error } = await supabase.from(resource.table).update(values).eq(pk, id).select(pk).maybeSingle();
      if (error || !changed) return { error: error ? friendly(error) : "Record was not updated." };
    }
  }

  if (resource.table === "news_articles" && savedId) {
    await syncTags(savedId, (extras._tags as string[]) ?? []);
  }
  const becamePublished = values.status === "published" && before?.status !== "published";
  if (fd.get("_notify") === "on" && becamePublished && savedId) {
    await createNotificationForContent(resource.table, savedId, values);
  }
  await audit(isNew ? "create" : becamePublished ? "publish" : "update", resource.table, savedId, {...diffKeys(before, values), ...(resource.table==="news_articles" && before?.source_id && (values.status==="published"||values.status==="scheduled") ? {source_review_confirmed:true} : {})});
  revalidatePath(`/admin/r/${key}`);
  revalidatePath("/", "layout");
  if (isNew) redirect(`/admin/r/${key}/${savedId}?saved=1`);
  return { ok: true, message: "Saved." };
}

async function createNotificationForContent(table: string, id: string, v: Record<string, unknown>) {
  if (table === "news_articles") {
    const slug = v.slug as string;
    const isBroker = v.news_type === "broker";
    await createNotification({
      title: String(v.title).slice(0, 160), body: (v.summary as string | null)?.slice(0, 300) ?? null, link: `/news/${slug}`,
      category: isBroker ? (v.broker_id ? "followed_broker" : "breaking_broker") : "trading",
      audience: isBroker && v.broker_id ? { type: "broker_followers", broker_id: v.broker_id } : v.market ? { type: "market", market: v.market } : { type: "all" },
      dedupeKey: `article:${id}`,
    });
  } else if (table === "banner_prompts" || table === "video_scripts") {
    const prompt = table === "banner_prompts";
    await createNotification({
      title: `New daily ${prompt ? "banner prompt" : "video script"}: ${String(v.title).slice(0, 120)}`, body: null,
      link: prompt ? `/dashboard/prompts#prompt-${id}` : `/dashboard/scripts#script-${id}`,
      category: prompt ? "new_prompt" : "new_script", audience: { type: "all" }, dedupeKey: `${table}:${id}`,
    });
  }
}

export async function deleteResourcesAction(key: string, ids: string[]): Promise<SaveState> {
  const resource = RESOURCES[key];
  if (!resource || resource.canDelete === false) return { error: "Not allowed" };
  await assertPermission(resource.deletePermission ?? resource.permission);
  if (!ids.length || ids.length > 200) return { error: "Select 1–200 records." };
  const supabase = await createSupabaseServer();
  const pk = PK[resource.table] ?? "id";
  const { error, count } = await supabase.from(resource.table).delete({ count: "exact" }).in(pk, ids);
  if (error) return { error: friendly(error) };
  if(!count)return {error:"No records were deleted."};
  await audit("delete", resource.table, ids.length === 1 ? ids[0] : null, { count, ids: ids.slice(0, 20) });
  revalidatePath(`/admin/r/${key}`);
  revalidatePath("/", "layout");
  return { ok: true, message: `Deleted ${count} record(s).` };
}

export async function bulkStatusAction(key: string, ids: string[], value: string): Promise<SaveState> {
  const resource = RESOURCES[key];
  if (!resource?.bulkStatus) return { error: "Not allowed" };
  await assertPermission(resource.permission);
  if (!resource.bulkStatus.values.some((v) => v.value === value)) return { error: "Invalid status" };
  if (!ids.length || ids.length > 200) return { error: "Select 1–200 records." };
  const supabase = await createSupabaseServer();
  const pk = PK[resource.table] ?? "id";
  if (resource.table === "news_articles" && ["published","scheduled","rejected"].includes(value)) {
    const {data: rows,error: lookupError} = await supabase.from("news_articles").select("id,source_id,status").in(pk,ids);
    if (lookupError || !rows || rows.length !== new Set(ids).size) return {error:"Some selected articles are unavailable."};
    if (rows.some(row=>row.source_id)) return {error:"Collected articles require individual source review or rejection reasons. Open each article instead."};
  }
  const { error, count } = await supabase.from(resource.table).update({ [resource.bulkStatus.field]: value }, { count: "exact" }).in(pk, ids);
  if (error) return { error: friendly(error) };
  if(!count)return {error:"No records were updated."};
  await audit(`bulk_${resource.bulkStatus.field}`, resource.table, null, { value, count, ids: ids.slice(0, 20) });
  revalidatePath(`/admin/r/${key}`);
  revalidatePath("/", "layout");
  return { ok: true, message: `Updated ${count} record(s).` };
}
