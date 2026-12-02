/** Runtime defense in depth for a Vercel preview. Never put the production
 * URL or this attestation in NEXT_PUBLIC_* configuration.
 * Canonical project URLs and an explicit operator-reviewed preview ref are
 * necessary, not sufficient: credentials and schema must be checked separately.
 */
function canonicalRef(value: string | undefined): string | null {
  return /^https:\/\/([a-z0-9]{20})\.supabase\.co\/?$/i.exec(value?.trim() ?? "")?.[1].toLowerCase() ?? null;
}
export function previewIsolationAllowed(input: {
  vercelEnv?: string; productionUrl?: string; previewUrl?: string; approvedPreviewRef?: string;
}): boolean {
  if (input.vercelEnv !== "preview") return true;
  const production = canonicalRef(input.productionUrl);
  const preview = canonicalRef(input.previewUrl);
  const approved = input.approvedPreviewRef?.trim().toLowerCase();
  return Boolean(production && preview && production !== preview && preview === approved);
}
export function databaseEnvironmentAllowed(): boolean {
  return previewIsolationAllowed({
    vercelEnv: process.env.VERCEL_ENV,
    productionUrl: process.env.FX_RELEASE_PRODUCTION_SUPABASE_URL,
    previewUrl: process.env.NEXT_PUBLIC_SUPABASE_URL,
    approvedPreviewRef: process.env.FX_APPROVED_PREVIEW_PROJECT_REF,
  });
}
