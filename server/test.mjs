// node server/test.mjs
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';
import {onRequestPost} from './functions/api/[[route]].js';

const sql = new DatabaseSync(':memory:');
sql.exec(readFileSync(new URL('schema.sql', import.meta.url), 'utf8'));
const DB = {prepare: q => ({bind: (...a) => ({
  first: async () => sql.prepare(q).get(...a) ?? null,
  run: async () => ({meta: {changes: Number(sql.prepare(q).run(...a).changes)}}),
})})};
const call = async (route, body) => {
  const r = await onRequestPost({request: new Request('https://x/api/' + route, {method: 'POST', body: JSON.stringify(body)}), env: {DB}, params: {route: [route]}});
  return [r.status, await r.json()];
};
const a = '11111111-1111-1111-1111-111111111111', b = '22222222-2222-2222-2222-222222222222';

const [, mine] = await call('me', {install: a});
assert.match(mine.code, /^[A-Z2-9]{6}$/);
assert.equal((await call('me', {install: a}))[1].code, mine.code, 'the code stays');
assert.equal((await call('redeem', {install: a, code: mine.code}))[0], 409, 'not your own');
assert.equal((await call('redeem', {install: b, code: 'ZZZZZZ'}))[0], 404);
assert.equal((await call('redeem', {install: b, code: mine.code.toLowerCase()}))[0], 200);
assert.equal((await call('redeem', {install: b, code: mine.code}))[0], 409, 'once only');
assert.equal((await call('me', {install: a}))[1].friends, 1);
assert.equal((await call('me', {install: b}))[1].invited, true);
assert.equal((await call('me', {install: 'nope'}))[0], 400);
await call('forget', {install: b});
assert.equal((await call('me', {install: a}))[1].friends, 0);
console.log('ok');
