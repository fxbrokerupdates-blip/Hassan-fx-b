import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
const marker='window.FXCalendar=Object.freeze({mount});';
const source=readFileSync(new URL('./calendar-api.js',import.meta.url),'utf8');
assert.ok(source.includes(marker));
const context={window:{}};
runInNewContext(source.replace(marker,'window.recovery={chooseArchiveSnapshot,archiveRetryMs};'),context);
const {chooseArchiveSnapshot:choose,archiveRetryMs:retry}=context.window.recovery;
// Opaque objects exercise cache mechanics, not fabricated economic observations.
const snapshot=(source,count)=>({source,rows:Array.from({length:count},()=>({}))});
test('initial fallback retries promptly',()=>{const s=choose(null,snapshot('static',2));assert.equal(s.cached,false);assert.equal(retry(s),60000);});
test('smaller fallback cannot replace verified database archive',()=>{const s=choose(snapshot('database',3),snapshot('github',2));assert.equal(s.source,'database');assert.equal(s.rows.length,3);assert.equal(s.cached,true);assert.equal(retry(s),60000);});
test('complete failure marks retained cache stale',()=>{const s=choose(snapshot('database',3),null);assert.equal(s.cached,true);assert.equal(s.rows.length,3);assert.equal(retry(s),60000);assert.equal(choose(null,null),null);});
test('recovered database clears stale flag and restores normal polling',()=>{const s=choose({...snapshot('database',3),cached:true},snapshot('database',3));assert.equal(s.cached,false);assert.equal(retry(s),900000);});
test('lagging database does not erase larger fallback',()=>{const s=choose(snapshot('github',4),snapshot('database',3));assert.equal(s.source,'github');assert.equal(s.cached,true);assert.equal(s.rows.length,4);});
