// Invitations: POST /api/me, /api/redeem and /api/forget, each with {install}. Deployed with the landing:
//   cd server && wrangler pages deploy --project-name scachs --branch master
// ponytail: no rate limit or App Attest, so an install can be made up. The prize is a cosmetic piece; add App Attest if it's abused.
const UUID = /^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$/;
const LETTERS = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const CODE = new RegExp(`^[${LETTERS}]{6}$`);
const json = (body, status = 200) => new Response(JSON.stringify(body), {status, headers: {'content-type': 'application/json', 'cache-control': 'no-store'}});
const me = (db, install) => db.prepare('SELECT code, invited_by FROM players WHERE install = ?').bind(install).first();

async function join(db, install) {
  for (let attempt = 0; attempt < 5; attempt++) {
    const found = await me(db, install);
    if (found) return found;
    const code = [...crypto.getRandomValues(new Uint8Array(6))].map(n => LETTERS[n % LETTERS.length]).join('');
    await db.prepare('INSERT OR IGNORE INTO players (install, code, created) VALUES (?, ?, ?)').bind(install, code, Date.now()).run();
  }
  return me(db, install);
}

export async function onRequestPost({request, env, params}) {
  let body;
  try { body = await request.json(); } catch { return json({error: 'bad'}, 400); }
  const install = String(body?.install ?? '').toUpperCase();
  if (!UUID.test(install)) return json({error: 'bad'}, 400);
  const route = [params.route].flat().join('/');

  if (route === 'me') {
    const player = await join(env.DB, install);
    const {n} = await env.DB.prepare('SELECT COUNT(*) AS n FROM players WHERE invited_by = ?').bind(player.code).first();
    return json({code: player.code, friends: n, invited: !!player.invited_by});
  }
  if (route === 'redeem') {
    const code = String(body.code ?? '').toUpperCase();
    const owner = CODE.test(code) && await env.DB.prepare('SELECT install FROM players WHERE code = ?').bind(code).first();
    if (!owner) return json({error: 'unknown'}, 404);
    if (owner.install === install) return json({error: 'self'}, 409);
    await join(env.DB, install);
    const done = await env.DB.prepare('UPDATE players SET invited_by = ? WHERE install = ? AND invited_by IS NULL').bind(code, install).run();
    return done.meta.changes ? json({ok: true}) : json({error: 'used'}, 409);
  }
  if (route === 'forget') {
    await env.DB.prepare('DELETE FROM players WHERE install = ?').bind(install).run();
    return json({ok: true});
  }
  return json({error: 'bad'}, 404);
}
