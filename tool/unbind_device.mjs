// Clears the device binding of users so they can bind a new device on
// their next sign-in (same effect as the admin "unbind" action).
//
// Uses the Firebase CLI login on this machine.
//   node tool/unbind_device.mjs                 # list bound users
//   node tool/unbind_device.mjs --apply <uid>.. # unbind those users
import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import path from 'node:path';
import { execSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';

const PROJECT = 'attendance-c4f81';
const args = process.argv.slice(2);
const apply = args.includes('--apply');
const targets = args.filter((a) => a !== '--apply');

const store = JSON.parse(
  readFileSync(
    path.join(homedir(), '.config', 'configstore', 'firebase-tools.json'),
    'utf8',
  ),
);
console.log(`Firebase CLI account: ${store.user?.email}  project: ${PROJECT}`);
const npmRoot = execSync('npm root -g').toString().trim();
const api = await import(
  pathToFileURL(path.join(npmRoot, 'firebase-tools', 'lib', 'api.js')).href
);
const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
  method: 'POST',
  headers: { 'content-type': 'application/x-www-form-urlencoded' },
  body: new URLSearchParams({
    refresh_token: store.tokens.refresh_token,
    client_id: api.clientId(),
    client_secret: api.clientSecret(),
    grant_type: 'refresh_token',
  }),
});
if (!tokenRes.ok) throw new Error(`token refresh failed: ${tokenRes.status}`);
const { access_token: token } = await tokenRes.json();
const auth = { authorization: `Bearer ${token}` };
const base = `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;
const mask = (e = '') => e.replace(/^(.{3}).*(@.*)$/, '$1***$2');

const r = await fetch(`${base}/users?pageSize=300`, { headers: auth });
if (!r.ok) throw new Error(`list users failed: ${r.status}`);
for (const d of (await r.json()).documents ?? []) {
  const f = d.fields ?? {};
  const uid = d.name.split('/').pop();
  const bound = f.boundDeviceId?.stringValue ?? null;
  console.log(
    `  ${uid}  ${mask(f.email?.stringValue)}  role=${f.role?.stringValue}  bound=${bound ? f.boundDeviceLabel?.stringValue ?? 'yes' : 'no'}`,
  );
  if (apply && targets.includes(uid) && bound) {
    const mask_ = ['boundDeviceId', 'boundDeviceLabel', 'boundDeviceAt']
      .map((p) => `updateMask.fieldPaths=${p}`)
      .join('&');
    // Fields in the mask but absent from the body are deleted.
    const u = await fetch(`https://firestore.googleapis.com/v1/${d.name}?${mask_}`, {
      method: 'PATCH',
      headers: { ...auth, 'content-type': 'application/json' },
      body: JSON.stringify({ fields: {} }),
    });
    console.log(`    -> ${u.ok ? 'unbound' : `FAILED ${u.status}`}`);
  }
}
