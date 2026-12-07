import "server-only";
import { cache } from "react";
import { createSupabasePublic } from "@/lib/supabase/server";
import { isDevelopmentMode } from "@/lib/env";
import { SAMPLE_BROKERS } from "@/lib/sample-data";
import { uniqueCurrentPromotions } from "./broker-promotion-rules";
import { hasRecordedLicenseCheck } from "./broker-license-rules";
import type { Broker } from "@/types/db";

export const listBrokers = cache(async (q?: string): Promise<Broker[]> => {
  const db = createSupabasePublic();
  if (!db) return isDevelopmentMode ? SAMPLE_BROKERS.filter((b) => !q || b.name.toLowerCase().includes(q.toLowerCase())) : [];
  let query = db.from("brokers").select("*").eq("status", "active");
  if (!isDevelopmentMode) query=query.eq("is_sample",false);
  if (q) query = query.ilike("name", `%${q.replace(/[%_]/g, "")}%`);
  const { data } = await query.order("is_featured", { ascending: false }).order("name").limit(500);
  return (data ?? []) as Broker[];
});

export interface BrokerDetail {
  broker: Broker;
  unavailable?: {regulations:boolean;promotions:boolean;reviews:boolean;sources:boolean};
  sources: { label: string; url: string; source_kind: string; checked_at: string }[];
  regulations: { id: string; regulator: string; legal_entity: string | null; license_number: string | null; jurisdiction: string | null; status: string; verification_url: string; verified_at: string | null; observed_disposition?:string|null; disposition_observed_on?:string|null; disposition_effective_on?:string|null; disposition_evidence_kind?:string|null; disposition_source?:string|null; disposition_summary?:string|null }[];
  promotions: { id: string; title: string; description: string | null; terms_url: string | null; source_url: string | null; starts_at: string | null; ends_at: string | null; is_verified: boolean; legal_entity?:string|null; eligible_regions?:string|null; public_listing_permitted?:boolean; checked_at?:string|null }[];
  reviews: { id: string; review_type: "editorial" | "user" | "sponsored"; rating: number | null; title: string; body: string; created_at: string }[];
}

export const getBroker = cache(async (slug: string): Promise<BrokerDetail | null> => {
  const db = createSupabasePublic();
  if (!db) {
    const b = isDevelopmentMode ? SAMPLE_BROKERS.find((x) => x.slug === slug) : undefined;
    return b ? { broker: b, regulations: [], promotions: [], reviews: [], sources: [] } : null;
  }
  let query=db.from("brokers").select("*").eq("slug",slug).eq("status","active");
  if(!isDevelopmentMode) query=query.eq("is_sample",false);
  const {data:broker,error}=await query.maybeSingle();
  if(error) throw new Error("Broker profile unavailable");
  if(!broker) return null;
  const now = new Date().toISOString();
  const [regs, promos, reviews, sources] = await Promise.all([
    db.from("broker_regulations").select("*").eq("broker_id", broker.id).order("regulator"),
    db.from("broker_promotions").select("*").eq("broker_id", broker.id).eq("status", "active").eq("is_verified", true).lte("starts_at", now).gt("ends_at", now).order("starts_at", { ascending: false }),
    db.from("broker_reviews").select("id,review_type,rating,title,body,created_at").eq("broker_id", broker.id).eq("status", "approved").order("created_at", { ascending: false }).limit(20),
    db.from("broker_profile_sources").select("label,url,source_kind,checked_at").eq("broker_id", broker.id).order("checked_at", { ascending: false }),
  ]);
  return {
    broker: broker as Broker,
    unavailable:{regulations:!!regs.error,promotions:!!promos.error,reviews:!!reviews.error,sources:!!sources.error},
    sources: (sources.data ?? []) as BrokerDetail["sources"],
    regulations: (regs.data ?? []) as BrokerDetail["regulations"],
    promotions: broker.is_sample?[]:uniqueCurrentPromotions((promos.data ?? []) as BrokerDetail["promotions"]),
    reviews: (reviews.data ?? []) as BrokerDetail["reviews"],
  };
});

export const listVerifiedLicenseRecords = cache(async (): Promise<{broker_id:string;regulator:string;legal_entity:string|null;jurisdiction:string|null;license_number:string|null;verified_at:string|null;verification_url:string}[]> => {
  const db = createSupabasePublic();
  if (!db) return [];
  const { data } = await db.from("broker_regulations").select("*").eq("status","verified").not("verified_at","is",null).limit(1000);
  // Legacy production schema may not have legal_entity yet. Retain fail-closed
  // evidence semantics while the additive migration is pending.
  return (data ?? []).filter(r => hasRecordedLicenseCheck(r));
});

/** Separate directory fetch with explicit error and bounded inventory state. */
export const directoryInventory = cache(async (): Promise<{brokers:Broker[];unavailable:boolean;truncated:boolean}> => {
  const db = createSupabasePublic();
  if (!db) return {brokers:isDevelopmentMode?SAMPLE_BROKERS:[],unavailable:!isDevelopmentMode,truncated:false};
  const brokers: Broker[] = [];
  const batch=250, cap=5000;
  for(let offset=0;offset<cap;offset+=batch){
    let query=db.from("brokers").select("*").eq("status","active");
    if(!isDevelopmentMode) query=query.eq("is_sample",false);
    const {data,error}=await query.order("is_featured",{ascending:false}).order("name").order("id").range(offset,offset+batch-1);
    if(error || !data) return {brokers:[],unavailable:true,truncated:false};
    brokers.push(...data as Broker[]);
    if(data.length<batch) return {brokers,unavailable:false,truncated:false};
  }
  let tail=db.from("brokers").select("id").eq("status","active");
  if(!isDevelopmentMode) tail=tail.eq("is_sample",false);
  const {data,error}=await tail.order("is_featured",{ascending:false}).order("name").order("id").range(cap,cap);
  return {brokers,unavailable:false,truncated:!!error||!!data?.length};
});
