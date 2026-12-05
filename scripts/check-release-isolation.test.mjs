import { test } from 'node:test';
import assert from 'node:assert/strict';
import { assessDatabaseIsolation as assess } from './check-release-isolation.mjs';
const production = 'https://aaaaaaaaaaaaaaaaaaaa.supabase.co';
const preview = 'https://bbbbbbbbbbbbbbbbbbbb.supabase.co';
test('distinct canonical projects', () => assert.deepEqual(assess(production, preview), { ok: true, reason: 'DISTINCT_PROJECT_URLS' }));
test('shared database including case and trailing slash', () => assert.deepEqual(assess(production, production.toUpperCase() + '/'), { ok: false, reason: 'SHARED_DATABASE_PROJECT' }));
test('missing or malformed project URL fails closed', () => {
  for (const invalid of [undefined, '', 'http://localhost:54321', 'https://example.com', production + '/rest/v1', production + '?token=secret', 'https://user@aaaaaaaaaaaaaaaaaaaa.supabase.co', production + ':443']) {
    assert.equal(assess(production, invalid).ok, false);
    assert.equal(assess(invalid, preview).ok, false);
  }
});
test('results never expose supplied URL', () => assert.equal(JSON.stringify(assess(production, preview)).includes('supabase.co'), false));
