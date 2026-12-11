import Link from "next/link";
import { notFound } from "next/navigation";
import { ArrowLeft, ExternalLink } from "lucide-react";
import { RESOURCES, PK } from "@/lib/admin/resources";
import { requirePermission } from "@/lib/auth";
import { createSupabaseServer } from "@/lib/supabase/server";
import { loadRelationOptions } from "@/lib/admin/relations";
import { toInputValue } from "@/lib/admin/validate";
import { saveResourceAction } from "@/app/admin/r/actions";
import { ResourceForm, type FormField } from "@/components/admin/resource-form";
import { AdminHeader, Card } from "@/components/admin/ui";
import { formatDate } from "@/lib/utils";
import { str, type RawParams } from "@/lib/params";
import { ResourceExtras } from "@/components/admin/resource-extras";
import {reviewSourceUrl} from "@/lib/news/editorial-review";
import {BrokerProfileFacts} from "@/components/brokers/profile-facts";

type Props = { params: Promise<{ resource: string; id: string }>; searchParams: Promise<RawParams> };

export default async function ResourceEdit({ params, searchParams }: Props) {
  const { resource: key, id: rawId } = await params;
  const r = RESOURCES[key];
  if (!r) notFound();
  await requirePermission(r.permission);
  const sp = await searchParams;
  const isNew = rawId === "new";
  const id = decodeURIComponent(rawId);
  if (isNew && r.canCreate === false) notFound();
  const supabase = await createSupabaseServer();
  const pk = PK[r.table] ?? "id";
  let row: Record<string, unknown> | null = null;
  if (!isNew) {
    const { data } = await supabase.from(r.table).select("*").eq(pk, id).maybeSingle();
    if (!data) notFound();
    row = data;
  }
  const rel = await loadRelationOptions(r);
  let tags: string[] = [];
  if (r.table === "news_articles" && row) {
    const { data } = await supabase.from("news_article_tags").select("news_tags(name)").eq("article_id", id);
    tags = ((data ?? []) as unknown as { news_tags: { name: string } | null }[]).map((t) => t.news_tags?.name ?? "").filter(Boolean);
  }
  const sourceResult = r.table==="news_articles"&&row?.source_id ? await supabase.from("news_sources").select("name,collection_permitted").eq("id",String(row.source_id)).maybeSingle() : null;
  const sourceUrl = reviewSourceUrl(row?.original_url);
  const fields: FormField[] = r.fields.map((f) => {
    let raw = row ? row[f.name] : (str(sp, f.name, 60) ?? (f.type === "date" ? new Date().toISOString().slice(0, 10) : f.default));
    if (f.name === "_tags") raw = tags;
    if (f.type === "readonly" && f.name.endsWith("_at") && raw) raw = formatDate(String(raw), "UTC", true);
    return {
      ...f, value: toInputValue(f, raw), checked: f.type === "boolean" ? Boolean(row ? row[f.name] : f.default) : undefined,
      relOptions: rel[f.name]?.filter((o) => o.value !== id),
    };
  });
  const action = saveResourceAction.bind(null, key, isNew ? null : id);
  const title = isNew ? `New ${r.singular}` : String(row?.[r.rowLabel] ?? r.singular);
  const publicHref = !isNew && row ? (r.table === "news_articles" && row.status === "published" ? `/news/${row.slug}` : r.table === "brokers" && row.status === "active" ? `/brokers/${row.slug}` : null) : null;
  return (
    <div className="max-w-5xl">
      <Link href={`/admin/r/${key}`} className="mb-3 inline-flex items-center gap-1 text-sm text-white/70 hover:text-gold-400"><ArrowLeft className="size-4" />{r.title}</Link>
      <AdminHeader title={title.length > 90 ? `${title.slice(0, 90)}…` : title} description={r.description}
        actions={publicHref ? <Link href={publicHref} target="_blank" className="btn-outline h-10 px-4">View live <ExternalLink className="size-4" /></Link> : undefined} />
      {sp.saved && <p role="status" className="mb-4 rounded-lg border border-emerald-500/40 bg-emerald-500/10 p-3 text-sm text-emerald-200">Created successfully.</p>}
      {row?.is_sample ? <p className="mb-4 rounded-lg border border-fuchsia-500/40 bg-fuchsia-500/10 p-3 text-sm text-fuchsia-100">This is development sample data. Delete it before launch.</p> : null}
      {r.table==="brokers"&&row&&<details className="card-plain p-4 mb-4"><summary className="cursor-pointer font-semibold">Preview saved source-backed profile (staff only)</summary><div className="mt-4"><p className="text-sm font-semibold">{String(row.name??"")}</p><p className="text-sm text-muted">{String(row.short_description??"No description recorded")}</p><BrokerProfileFacts data={row.profile_facts}/></div></details>}
      <div className="grid gap-6 xl:grid-cols-[1fr_300px]">
        <ResourceForm action={action} fields={fields} extra={r.table==="news_articles"&&row?.source_id?<Card title="Individual editorial review"><div data-editorial-review className="space-y-3"><p className="font-semibold">{String(row.title??"")}</p><p className="whitespace-pre-wrap text-sm">{String(row.summary??"No editorial summary recorded.")}</p><details><summary>Saved article content</summary><p className="whitespace-pre-wrap break-words text-sm">{String(row.content??"No editorial content recorded.")}</p></details><p>Source: {sourceResult?.data?.name??"Unavailable"}</p><p>Collection permission: {sourceResult?.data?.collection_permitted===true?"Recorded":"Not established"}</p><p>Original publication: {String(row.original_published_at??"Unavailable")}</p>{sourceUrl&&<a href={sourceUrl} target="_blank" rel="noopener noreferrer" className="text-gold-400 underline">Open original source</a>}<p className="text-xs text-muted">Collection permission does not establish republication rights. Review the original source and any duplicate before approval.</p><label className="flex items-start gap-2 text-sm"><input type="checkbox" name="_source_accuracy_confirmed" className="mt-1"/>I individually checked the source, factual accuracy and duplicate risk.</label><label className="flex items-start gap-2 text-sm"><input type="checkbox" name="_source_rights_confirmed" className="mt-1"/>I checked publication rights for this article and its edited content.</label><p className="text-xs text-muted">For rejection, enter the reason in Review note. Bulk publishing and rejection are disabled for collected articles.</p></div></Card>:undefined} notifyOption={["news_articles", "banner_prompts", "video_scripts"].includes(r.table)} />
        <div className="space-y-4">
          {!isNew && row && (
            <Card title="Record">
              <dl className="space-y-1 text-xs text-muted">
                <div><dt className="inline">ID: </dt><dd className="inline break-all font-mono">{String(row[pk])}</dd></div>
                {"created_at" in row && <div>Created: {formatDate(String(row.created_at), "UTC", true)}</div>}
                {"updated_at" in row && <div>Updated: {formatDate(String(row.updated_at), "UTC", true)}</div>}
              </dl>
            </Card>
          )}
          {!isNew && <ResourceExtras resourceKey={key} id={id} row={row} />}
        </div>
      </div>
    </div>
  );
}
