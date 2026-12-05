import {DirectRegisterNote} from "@/components/brokers/direct-register-note";
import Link from "next/link";
import {ResearchStats} from "@/components/layout/research-widgets";
import type { Metadata } from "next";
import {BrokerLogo} from "@/components/brokers/broker-logo";
import {BrokerProfileFacts} from "@/components/brokers/profile-facts";
import {safeCardImage} from "@/lib/home-card-policy";
import { notFound } from "next/navigation";
import { BadgeCheck, ExternalLink, ShieldAlert } from "lucide-react";
import { pricingFor, roundTurnUsd } from "@/lib/data/broker-pricing";
import {entityEvidenceFor,entityDisclosureLabel,ENTITY_EVIDENCE_RESEARCH_DATE} from "@/lib/data/broker-entity-evidence";
import { getBroker } from "@/lib/data/brokers";
import {hasRecordedLicenseCheck,recordedLicenseStatus} from "@/lib/data/broker-license-rules";
import {isHttpsEvidence,isPublicOfferEvidence} from "@/lib/data/broker-promotion-rules";
import { listNews } from "@/lib/data/news";
import { PageHeader } from "@/components/news/page-header";

import { BrokerReviewForm } from "@/components/brokers/review-form";
import { getSiteConfig } from "@/lib/data/site";
import { FollowButton } from "@/components/brokers/follow-button";
import { SaveButton } from "@/components/news/save-button";
import { ReportButton } from "@/components/news/report-button";
import { TrackedLink } from "@/components/analytics/tracked-link";
import { TrackOnMount } from "@/components/analytics/track-on-mount";
import { RichText } from "@/components/ui/rich-text";
import { SampleBadge } from "@/components/news/badges";
import { formatDate } from "@/lib/utils";
import { pageMetadata } from "@/lib/seo";

type Props = { params: Promise<{ slug: string }> };
export const dynamic = "force-dynamic";

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { slug } = await params;
  const d = await getBroker(slug);
  if (!d) return { title: "Broker not found",robots:{index:false,follow:false} };
  return pageMetadata({ title: `${d.broker.name} — Broker Profile, News & Review`, description: d.broker.short_description ?? `Research ${d.broker.name}: broker profile, recorded source checks, news and available reviews.`,
    path: `/brokers/${slug}`, image: safeCardImage(d.broker.logo_url)?d.broker.logo_url:null, noindex: d.broker.is_sample });
}

function Row({ label, value }: { label: string; value: React.ReactNode }) {
  const missing = value === null || value === undefined || value === "" || (Array.isArray(value) && value.length === 0);
  return (
    <div className="grid grid-cols-1 sm:grid-cols-[minmax(0,140px)_minmax(0,1fr)] gap-2 border-b border-white/5 py-2.5 text-sm">
      <dt className="text-muted">{label}</dt><dd className="min-w-0 break-words">{missing?<span className="text-muted">Not recorded</span>:Array.isArray(value) && value.every(v=>typeof v==="string") ? value.join(", ") : value}</dd>
    </div>
  );
}

export default async function BrokerProfilePage({ params }: Props) {
  const { slug } = await params;
  const d = await getBroker(slug);
  if (!d) notFound();
  const { broker: b, regulations, promotions, reviews, sources, unavailable } = d;
  const [news, config] = await Promise.all([listNews({ broker: slug, pageSize: 6 }),getSiteConfig()]);
  const entitySources=entityEvidenceFor(b);
  const editorial = reviews.filter((r) => r.review_type === "editorial");
  const userReviews = reviews.filter((r) => r.review_type === "user");
  const sponsored = reviews.filter((r) => r.review_type === "sponsored");
  return (
    <>
      <PageHeader title={b.name} crumbs={[{ name: "Home", path: "/" }, { name: "Broker Reviews", path: "/brokers" }, { name: b.name, path: `/brokers/${slug}` }]} />
      <TrackOnMount event="broker_view" content_type="broker" content_id={b.id} />
      <div className="container-site grid gap-8 py-8 lg:grid-cols-[1fr_340px] fx-broker-profile">
        <div className="min-w-0 space-y-8">
          <section className="card-plain flex flex-wrap items-center gap-5 p-6">
            <BrokerLogo name={b.name} url={b.logo_url}/>
            <div className="min-w-0 flex-1">
              <div className="flex flex-wrap items-center gap-2">
                <h2 className="font-display text-2xl font-bold">{b.name}</h2>
                {b.is_sponsored && <span className="badge-warm">Sponsored placement</span>}
                <SampleBadge show={b.is_sample} />
              </div>
              {b.short_description && <p className="mt-1 text-white/75">{b.short_description}</p>}
              <p className="mt-1 text-xs text-muted">Profile recorded check: {b.last_verified_at ? formatDate(b.last_verified_at) : "not yet verified"}</p>
            </div>
            <div className="flex flex-wrap gap-2">
              {!b.is_sample&&<FollowButton brokerId={b.id} />}
              <SaveButton type="broker" id={b.id} title={b.name} label />
              {!b.is_sample&&<Link className="btn-outline h-10 px-4" href={"/compare-brokers?compare="+encodeURIComponent(b.slug)}>Compare broker</Link>}
              <a className="btn-outline h-10 px-4" href="#broker-news">Broker news</a>
              {b.website_url && !b.is_sample && isPublicOfferEvidence(b.website_url) && (
                <TrackedLink href={b.website_url} external event="external_link_click" content_type="broker" content_id={b.id} className="btn-outline h-10 px-4">
                  {sources.some(s=>s.source_kind==="broker_disclosure"&&s.url===b.website_url)?"Broker website":"Recorded website — confirm identity"} <ExternalLink className="size-4" />
                </TrackedLink>
              )}
            </div>
          </section>
          <ResearchStats items={[{label:"Checked entity records",value:unavailable?.regulations?"Unavailable":regulations.filter(r=>!b.is_sample&&hasRecordedLicenseCheck(r)).length},{label:"Source references",value:unavailable?.sources?"Unavailable":sources.filter(s=>isHttpsEvidence(s.url)).length},{label:"Current listed offers",value:unavailable?.promotions?"Unavailable":promotions.length}]}/>
          {b.affiliate_disclosure && (
            <p className="rounded-lg border border-amber-500/40 bg-amber-500/10 p-3 text-sm text-amber-100"><strong>Disclosure:</strong> {b.affiliate_disclosure}</p>
          )}

          <section id="broker-details">
            <h2 className="section-title mb-3">Key <span className="gold-text">information</span></h2><p className="text-xs text-muted mb-2">Recorded directory fields; not necessarily source-verified or available under every entity. See the scoped evidence below.</p>
            <dl className="card-plain px-5 py-2">
              <Row label="Founded" value={b.founded_year} />
              <Row label="Headquarters" value={b.headquarters} />
              <Row label="Countries served" value={b.countries_served} />
              <Row label="Trading platforms" value={b.platforms} />
              <Row label="Account types" value={b.account_types} />
              <Row label="Minimum deposit" value={b.min_deposit} />
              <Row label="Instruments" value={b.instruments} />
              <Row label="Deposit & withdrawal" value={b.payment_methods} />
              <Row label="Social" value={Object.entries(b.social_links ?? {}).filter(([, u]) => isHttpsEvidence(u)).map(([k, u]) => (
                <a key={k} href={u} target="_blank" rel="noopener noreferrer nofollow" className="mr-3 capitalize text-gold-400 hover:underline">{k}</a>))} />
            </dl>
          </section>

          <BrokerProfileFacts data={b.profile_facts}/>
          <section id="broker-regulation">
            <h2 className="section-title mb-3">Regulation <span className="gold-text">& licenses</span></h2>
            {regulations.length === 0 ? (
              <p className="flex items-center gap-2 text-sm text-white/70"><ShieldAlert className="size-4 text-amber-400" />{unavailable?.regulations?"License records could not be loaded.":"No license information with a verification source has been added yet."}</p>
            ) : (
              <div className="card-plain overflow-x-auto">
                <table className="table-clean">
                  <thead><tr><th>Regulator</th><th>License</th><th>Jurisdiction</th><th>Status</th><th>Source</th></tr></thead>
                  <tbody>
                    {regulations.map((r) => (
                      <tr key={r.id}>
                        <td>{r.regulator}<br/><span className="text-xs text-muted">{r.legal_entity??"Entity not recorded"}</span>{!b.is_sample&&<DirectRegisterNote slug={b.slug} record={r}/>}</td><td>{r.license_number ?? "—"}</td><td>{r.jurisdiction ?? "—"}</td>
                        <td>{!b.is_sample&&hasRecordedLicenseCheck(r) ? <span className="flex items-center gap-1 text-emerald-400"><BadgeCheck className="size-4" />Recorded checked {r.verified_at && formatDate(r.verified_at)}</span> : <span className="text-amber-300">{b.is_sample?"Sample record":recordedLicenseStatus(r)}</span>}</td>
                        <td>{isHttpsEvidence(r.verification_url)?<a href={r.verification_url} target="_blank" rel="noopener noreferrer nofollow" className="text-gold-400 hover:underline">Check source</a>:"Source unavailable"}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
            <p className="mt-2 text-xs text-muted">Always confirm license status directly on the regulator’s official register.</p>
          </section>

          {entitySources.length>0&&<section aria-label="Official register research" id="broker-entity-research">
            <h2 className="section-title mb-3">Official register <span className="gold-text">research</span></h2>
            <p className="mb-3 text-xs text-muted">Research retrieved {ENTITY_EVIDENCE_RESEARCH_DATE}. Cached public records may be outdated; this section does not change the recorded licence status above or establish current authorization.</p>
            {entitySources.map(e=><article key={e.licence} className="card-plain p-4 space-y-2 text-sm">
              <h3 className="font-semibold">{e.entity}</h3>
              <p>CySEC · Cyprus · Licence {e.licence}</p>
              <p className="text-muted">Domains in retrieved register: {e.domains.join(", ")}</p>
              <p className="text-xs text-muted">{e.registerSnapshot}. Confirm current status, permissions, domain and contracting entity directly.</p>
              <a className="text-gold-400 underline" href={e.register} target="_blank" rel="noopener noreferrer nofollow">Official regulator entry</a>
              <p>{e.disclosure}</p>
              <a className="text-gold-400 underline" href={e.disclosureUrl} target="_blank" rel="noopener noreferrer nofollow">{entityDisclosureLabel(e)}</a>
            </article>)}
          </section>}
          <section id="broker-pricing">
            <h2 className="section-title mb-3">EUR/USD <span className="gold-text">trading costs</span></h2>
            {!b.is_sample && pricingFor(b.slug).length > 0 ? <div className="card-plain overflow-x-auto"><table className="table-clean"><thead><tr><th>Entity &amp; account</th><th>Min / avg spread</th><th>USD commission / side</th><th>Retail leverage</th><th>Estimated avg round turn</th></tr></thead><tbody>{pricingFor(b.slug).map(p=><tr key={p.entity+"-"+p.account+"-"+p.platform}><td>{p.entity}<br/>{p.account} · {p.platform}<br/><span className="text-xs text-muted">USD account · {p.checkedOn} · {p.sources.map(s=><a key={s.url} href={s.url} target="_blank" rel="noopener noreferrer nofollow" className="mr-2 text-gold-400 underline">{s.label}</a>)}</span></td><td>{p.minPips ?? "—"} / {p.avgPips ?? "—"} pips</td><td>{p.commissionUsdPerLotSide === null ? "—" : "$"+p.commissionUsdPerLotSide}</td><td>{p.retailLeverage ?? "Not recorded"}</td><td>{roundTurnUsd(p,"average") === null ? "—" : "$"+roundTurnUsd(p,"average")?.toFixed(2)}</td></tr>)}</tbody></table></div> : <p className="text-sm text-muted">Entity-specific pricing not yet recorded.</p>}
            <p className="mt-2 text-xs text-muted">Not live quotes. Cost estimates are for one standard lot, excluding financing, slippage and other charges. Refer to the source links below and confirm current terms.</p>
          </section>
          <section id="broker-evidence">
            <h2 className="section-title mb-3">Evidence <span className="gold-text">&amp; sources</span></h2>
            <p className="mb-3 text-xs text-muted">Broker disclosures are not independent regulatory verification. Availability and terms vary by legal entity.</p>
            {sources.length ? <ul className="card-plain divide-y divide-white/10 px-4">{sources.map((s,i) => <li key={i} className="py-3 text-sm">{isHttpsEvidence(s.url) ? <a href={s.url} target="_blank" rel="noopener noreferrer nofollow" className="text-gold-400 hover:underline">{s.label}</a> : <span>{s.label}</span>}<span className="mt-1 block text-xs text-muted">Source recorded {formatDate(s.checked_at)} · {s.source_kind.replaceAll("_"," ")}</span></li>)}</ul> : <p className="text-sm text-muted">{unavailable?.sources?"Supporting sources could not be loaded.":"No supporting sources recorded yet."}</p>}
          </section>
          {promotions.length === 0 && <section><h2 className="section-title mb-3">Current <span className="gold-text">promotions</span></h2><p className="text-sm text-muted">{unavailable?.promotions?"Offer records could not be loaded.":"No verified, currently dated offers are listed. Eligibility and availability depend on your jurisdiction."}</p></section>}
          {promotions.length > 0 && (
            <section>
              <h2 className="section-title mb-3">Current <span className="gold-text">promotions</span></h2>
              <div className="grid gap-3">
                {promotions.map((p) => (
                  <div key={p.id} className="card-plain p-4">
                    <p className="font-semibold">{p.title}</p><p className="mt-1 text-xs text-muted">Source-checked offer · Confirm eligibility and terms for your region.</p>
                    {p.description && <p className="mt-1 text-sm text-white/75">{p.description}</p>}
                    <p className="text-xs text-muted">Offering entity: {p.legal_entity} · Eligibility: {p.eligible_regions}</p><p className="text-xs text-muted">Source checked {p.checked_at?.slice(0,10)}</p>
                    <p className="mt-2 text-xs text-muted">{p.ends_at ? `Ends ${formatDate(p.ends_at)}` : "End date not recorded"} {p.terms_url && <a className="ml-2 text-gold-400" href={p.terms_url} target="_blank" rel="noopener noreferrer nofollow">Terms</a>} {p.source_url && <a className="ml-2 text-gold-400" href={p.source_url} target="_blank" rel="noopener noreferrer nofollow">Official source</a>}</p>
                  </div>
                ))}
              </div>
            </section>
          )}

          <section>
            <h2 className="section-title mb-3">Editorial <span className="gold-text">review</span></h2>
            {b.editorial_review || editorial.length ? (
              <div className="card-plain p-5">
                <p className="mb-2 text-xs font-semibold uppercase tracking-wide text-gold-400">Editorial review — check evidence and disclosures</p>
                {b.editorial_review && <RichText text={b.editorial_review} className="prose-fx text-base" />}
                {editorial.map((r) => <div key={r.id} className="mt-4"><p className="font-semibold">{r.title}</p><RichText text={r.body} className="prose-fx text-base" /></div>)}
              </div>
            ) : <p className="text-sm text-white/70">{unavailable?.reviews?"Review records could not be loaded.":"No editorial review published yet."}</p>}
            {sponsored.map((r) => (
              <div key={r.id} className="card-plain mt-4 border-amber-500/40 p-5">
                <p className="mb-2 text-xs font-semibold uppercase tracking-wide text-amber-300">Sponsored content — paid by the broker</p>
                <p className="font-semibold">{r.title}</p><RichText text={r.body} className="prose-fx text-base" />
              </div>
            ))}
            {userReviews.length > 0 && (
              <div className="mt-6">
                <h3 className="mb-2 font-display font-bold">Member reviews</h3>
                {userReviews.map((r) => (
                  <div key={r.id} className="border-b border-white/10 py-3">
                    <p className="font-semibold">{r.title} {r.rating && <span className="text-gold-400">· {r.rating}/5</span>}</p>
                    <p className="text-sm text-white/75">{r.body}</p>
                  </div>
                ))}
              </div>
            )}
          </section>
          {!b.is_sample && config.flags.user_reviews && <BrokerReviewForm brokerId={b.id}/>}
          <ReportButton contentType="broker" contentId={b.id} />
        </div>
        <aside className="fx-profile-aside">
          <nav className="fx-profile-jump card-plain" aria-label="Broker profile sections"><h2>Profile overview</h2>{[["Key information","#broker-details"],["Regulation & licences","#broker-regulation"],["Trading costs","#broker-pricing"],["Evidence & sources","#broker-evidence"]].map(([label,href])=><a key={href} href={href}>{label}</a>)}<a href="#broker-profile-facts">Source-backed profile details</a><Link href={"/compare-brokers?compare="+encodeURIComponent(b.slug)}>Compare brokers →</Link></nav>
          <section id="broker-news" className="card-plain p-4">
            <h2 className="mb-3 font-display text-lg font-bold">{b.name} <span className="gold-text">news</span></h2>
            {news.items.filter(a=>a.broker_id===b.id&&!a.is_sample).length ? news.items.filter(a=>a.broker_id===b.id&&!a.is_sample).map(a=><article key={a.id} className="border-b border-white/10 py-3 text-sm break-words"><Link className="font-semibold hover:text-gold-400" href={"/news/"+a.slug}>{a.title}</Link><p className="text-xs text-muted">{a.original_published_at||a.published_at?formatDate(a.original_published_at??a.published_at!):"Date unavailable"} · {a.source_name??"Source not recorded"} · {a.category?.name??"Category not recorded"}</p></article>) : <p className="text-sm text-muted">{news.error?"Broker news could not be loaded.":"No broker-specific news yet."}</p>}
          </section>
        </aside>
      </div>
    </>
  );
}
