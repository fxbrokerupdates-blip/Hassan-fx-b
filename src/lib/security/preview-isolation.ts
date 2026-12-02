/** Runtime defense in depth for a Vercel preview. Never put the production
 * URL or this attestation in NEXT_PUBLIC_* configuration.
 * Canonical project URLs and an explicit operator-reviewed preview ref are
 * necessary, not sufficient: credentials and schema must be checked separately.
 */
function canonicalRef(value: string | undefined): string | null {
  return /^https:\/\/([a-z0-9]{20})\.supabase\.co\/?$/i.exec(value?.trim() ?? "")?.[1].toLowerCase() ?? null;
}
export function previewIsolationAllowed(input: {
  vercelEnv?: string; appEnv?: string; productionUrl?: string; previewUrl?: string; approvedPreviewRef?: string;
}): boolean {
  if (input.vercelEnv !== "preview" && input.appEnv !== "preview") return true;
  const production = canonicalRef(input.productionUrl);
  const preview = canonicalRef(input.previewUrl);
  const approved = input.approvedPreviewRef?.trim().toLowerCase();
  return Boolean(production && preview && production !== preview && preview === approved);
}
export function databaseEnvironmentAllowed(): boolean {
  return previewIsolationAllowed({
    vercelEnv: process.env.VERCEL_ENV,
    appEnv: process.env.NEXT_PUBLIC_APP_ENV,
    productionUrl: process.env.FX_RELEASE_PRODUCTION_SUPABASE_URL,
    previewUrl: process.env.NEXT_PUBLIC_SUPABASE_URL,
    approvedPreviewRef: process.env.FX_APPROVED_PREVIEW_PROJECT_REF,
  });
}

/** Email callbacks must never use the shared production site URL from preview.
 * A preview callback origin is accepted only from the deployment's server-side
 * Vercel hostname and explicitly approved after auth redirect configuration.
 */
export function emailAuthOrigin(input: {vercelEnv?:string;appEnv?:string;siteUrl:string;deploymentHost?:string;emailReady?:string}): string | null {
  if(input.vercelEnv!=="preview" && input.appEnv!=="preview") return input.siteUrl;
  if(input.emailReady!=="1") return null;
  const host=input.deploymentHost?.trim().toLowerCase()??"";
  return /^[a-z0-9][a-z0-9-]*\.vercel\.app$/.test(host) ? "https://"+host : null;
}
export function configuredEmailAuthOrigin(siteUrl:string):string|null{
  return emailAuthOrigin({siteUrl,vercelEnv:process.env.VERCEL_ENV,appEnv:process.env.NEXT_PUBLIC_APP_ENV,deploymentHost:process.env.VERCEL_URL,emailReady:process.env.FX_PREVIEW_EMAIL_AUTH_READY});
}
