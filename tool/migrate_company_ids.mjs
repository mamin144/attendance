// One-off migration: users/{uid}.companyId (string) -> companyIds [id].
//
// Uses the Firebase CLI login on this machine (no service account).
//   node tool/migrate_company_ids.mjs            # dry run: prints the plan
//   node tool/migrate_company_ids.mjs --apply    # writes companyIds
//
// companyId is left in place (the rules ignore it) so the change is easy
// to undo. Run BEFORE deploying the companyIds rules.
import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import path from 'node:path';
import { execSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';

const PROJECT = 'attendance-c4f81';
const apply = process.argv.includes('--apply');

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

const base = `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;
const auth = { authorization: `Bearer ${token}` };
const mask = (e = '') => e.replace(/^(.{3}).*(@.*)$/, '$1***$2');

let pageToken = '';
const plan = [];
let total = 0;
do {
  const url = `${base}/users?pageSize=300${pageToken ? `&pageToken=${pageToken}` : ''}`;
  const r = await fetch(url, { headers: auth });
  if (!r.ok) throw new Error(`list users failed: ${r.status} ${await r.text()}`);
  const body = await r.json();
  for (const d of body.documents ?? []) {
    total++;
    const f = d.fields ?? {};
    const legacy = f.companyId?.stringValue;
    const hasList = f.companyIds?.arrayValue !== undefined;
    if (legacy && !hasList) {
      plan.push({
        name: d.name,
        uid: d.name.split('/').pop(),
        legacy,
        email: f.email?.stringValue,
        role: f.role?.stringValue,
      });
    }
  }
  pageToken = body.nextPageToken ?? '';
} while (pageToken);

console.log(`${total} user document(s), ${plan.length} to migrate:`);
for (const p of plan) {
  console.log(
    `  ${p.uid}  ${mask(p.email)}  role=${p.role}  companyId=${p.legacy} -> companyIds=[${p.legacy}]`,
  );
}
if (!apply) {
  console.log('Dry run. Re-run with --apply to write.');
  process.exit(0);
}
for (const p of plan) {
  const r = await fetch(
    `https://firestore.googleapis.com/v1/${p.name}?updateMask.fieldPaths=companyIds&currentDocument.exists=true`,
    {
      method: 'PATCH',
      headers: { ...auth, 'content-type': 'application/json' },
      body: JSON.stringify({
        fields: {
          companyIds: { arrayValue: { values: [{ stringValue: p.legacy }] } },
        },
      }),
    },
  );
  console.log(`  ${p.uid}: ${r.ok ? 'migrated' : `FAILED ${r.status}`}`);
}
