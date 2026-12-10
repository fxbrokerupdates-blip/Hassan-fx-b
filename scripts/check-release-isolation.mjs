import { pathToFileURL } from 'node:url';

function projectRef(value) {
  if (typeof value !== 'string') return null;
  const match = /^https:\/\/([a-z0-9]{20})\.supabase\.co\/?$/i.exec(value.trim());
  return match ? match[1].toLowerCase() : null;
}

export function assessDatabaseIsolation(production, preview) {
  const prod = projectRef(production);
  const candidate = projectRef(preview);
  if (!prod || !candidate) return { ok: false, reason: 'MISSING_OR_UNSUPPORTED_PROJECT_URL' };
  if (prod === candidate) return { ok: false, reason: 'SHARED_DATABASE_PROJECT' };
  return { ok: true, reason: 'DISTINCT_PROJECT_URLS' };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const result = assessDatabaseIsolation(process.env.FX_RELEASE_PRODUCTION_SUPABASE_URL, process.env.FX_RELEASE_PREVIEW_SUPABASE_URL);
  console.log(JSON.stringify(result));
  if (!result.ok) process.exitCode = 1;
}
