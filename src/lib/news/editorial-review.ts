export function reviewSourceUrl(value: unknown): string | null {
  try {
    const u = new URL(String(value ?? ""));
    return u.protocol === "https:" && !u.username && !u.password ? u.href : null;
  } catch { return null; }
}
export function collectedReviewError(before: Record<string, unknown>, next: Record<string, unknown>, confirmed: boolean, collectionPermitted: boolean, now = Date.now()): string | null {
  if (!before.source_id) return null;
  const publishing = next.status === "published" || next.status === "scheduled";
  if (!publishing) {
    if (next.status === "rejected" && before.status !== "rejected" && !String(next.needs_review_reason ?? "").trim()) return "Record a rejection reason before rejecting this collected article.";
    return null;
  }
  if (!confirmed) return "Confirm individual source, accuracy and publication-rights review before publishing or scheduling.";
  if (!collectionPermitted) return "The linked source is missing or collection permission is not recorded.";
  if (!reviewSourceUrl(next.original_url)) return "A valid HTTPS original source URL is required.";
  const date = Date.parse(String(next.original_published_at ?? ""));
  if (!Number.isFinite(date) || date > now) return "A valid past original publication time is required.";
  if (!String(next.summary ?? "").trim() && !String(next.content ?? "").trim()) return "Add an original editorial summary or content before publishing.";
  return null;
}
