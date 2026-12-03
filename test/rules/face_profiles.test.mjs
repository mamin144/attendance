// Emulator tests: on-device face verification data.
//   companies/{cid}/faceProfiles/{uid}, company face settings, and the
//   face fields on attendance records.
//
// Run from the repo root (Java 21 + firebase-tools):
//   firebase emulators:exec --only firestore --project demo-attendance-rules \
//     "node --test --test-concurrency=1 test/rules/face_profiles.test.mjs"

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  GeoPoint,
  Timestamp,
  deleteDoc,
  doc,
  getDoc,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

const here = path.dirname(fileURLToPath(import.meta.url));
const rules = readFileSync(path.join(here, '..', '..', 'firestore.rules'), 'utf8');

let env;
const db = (uid) => env.authenticatedContext(uid).firestore();
const HOUR = 3600 * 1000;

const people = {
  owner: { role: 'owner' },
  adminA: { role: 'admin', companyIds: ['A'] },
  adminB: { role: 'admin', companyIds: ['B'] },
  empA: { role: 'employee', companyIds: ['A'] },
  emp2A: { role: 'employee', companyIds: ['A'] },
};

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-attendance-rules',
    firestore: { rules },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const fs = ctx.firestore();
    for (const [uid, p] of Object.entries(people)) {
      await setDoc(doc(fs, 'users', uid), {
        name: uid,
        email: `${uid}@example.com`,
        department: 'HR',
        status: 'active',
        boundDeviceId: `device-${uid}`,
        ...p,
      });
    }
    await setDoc(doc(fs, 'companies', 'A'), { name: 'Co A' });
    await setDoc(doc(fs, 'companies', 'B'), { name: 'Co B' });
    await setDoc(doc(fs, 'companies', 'A', 'faceProfiles', 'emp2A'), {
      embedding: emb(),
      model: 'sface-2021dec',
      samples: 5,
    });
  });
});

const emb = (n = 128) => Array.from({ length: n }, (_, i) => Math.sin(i));

const profile = (extra = {}) => ({
  embedding: emb(),
  model: 'sface-2021dec',
  samples: 5,
  consentAt: serverTimestamp(),
  enrolledAt: serverTimestamp(),
  enrolledBy: 'empA',
  ...extra,
});

const faceDoc = (uid, who, cid = 'A') =>
  doc(db(who), 'companies', cid, 'faceProfiles', uid);

describe('faceProfiles', () => {
  test('an employee enrolls themselves once', async () => {
    await assertSucceeds(setDoc(faceDoc('empA', 'empA'), profile()));
  });

  test('an employee cannot enroll someone else', async () => {
    await assertFails(
      setDoc(faceDoc('emp2A', 'empA'), profile({ enrolledBy: 'empA' })),
    );
    await assertFails(
      setDoc(faceDoc('x', 'empA'), profile({ enrolledBy: 'empA' })),
    );
  });

  test('an existing enrollment cannot be replaced or edited', async () => {
    await assertFails(
      setDoc(faceDoc('emp2A', 'emp2A'), profile({ enrolledBy: 'emp2A' })),
    );
    await assertFails(updateDoc(faceDoc('emp2A', 'emp2A'), { samples: 3 }));
    await assertFails(updateDoc(faceDoc('emp2A', 'adminA'), { samples: 3 }));
  });

  test('the shape is checked', async () => {
    await assertFails(setDoc(faceDoc('empA', 'empA'), profile({ embedding: emb(127) })));
    await assertFails(setDoc(faceDoc('empA', 'empA'), profile({ model: 7 })));
    await assertFails(setDoc(faceDoc('empA', 'empA'), profile({ samples: 0 })));
    await assertFails(
      setDoc(faceDoc('empA', 'empA'), profile({ enrolledAt: Timestamp.now() })),
    );
    await assertFails(setDoc(faceDoc('empA', 'empA'), profile({ photo: 'x' })));
    const noConsent = profile();
    delete noConsent.consentAt;
    await assertFails(setDoc(faceDoc('empA', 'empA'), noConsent));
  });

  test('per-pose templates and up to 30 samples are accepted', async () => {
    await assertSucceeds(
      setDoc(
        faceDoc('empA', 'empA'),
        profile({
          samples: 30,
          poses: { front: emb(), left: emb(), right: emb(), up: emb(), down: emb() },
        }),
      ),
    );
  });

  test('pose templates are checked', async () => {
    const bad = (extra) => setDoc(faceDoc('empA', 'empA'), profile(extra));
    await assertFails(bad({ samples: 31 }));
    await assertFails(bad({ poses: { front: emb(127) } }));
    await assertFails(bad({ poses: { sideways: emb() } }));
    await assertFails(bad({ poses: { front: 'x' } }));
    await assertFails(bad({ poses: 'front' }));
  });

  test('the company admin enrolls an employee of their company', async () => {
    await assertSucceeds(
      setDoc(faceDoc('empA', 'adminA'), profile({ enrolledBy: 'adminA' })),
    );
    await assertFails(
      setDoc(faceDoc('empA', 'adminB', 'A'), profile({ enrolledBy: 'adminB' })),
    );
  });

  test('read: the person and the company admin only', async () => {
    await assertSucceeds(getDoc(faceDoc('emp2A', 'emp2A')));
    await assertSucceeds(getDoc(faceDoc('emp2A', 'adminA')));
    await assertFails(getDoc(faceDoc('emp2A', 'empA')));
    await assertFails(getDoc(faceDoc('emp2A', 'adminB', 'A')));
  });

  test('delete: the company admin only', async () => {
    await assertFails(deleteDoc(faceDoc('emp2A', 'emp2A')));
    await assertSucceeds(deleteDoc(faceDoc('emp2A', 'adminA')));
  });
});

describe('company face settings', () => {
  const company = (who, cid = 'A') => doc(db(who), 'companies', cid);

  test('the company admin turns the face check on', async () => {
    await assertSucceeds(
      updateDoc(company('adminA'), {
        faceRequired: true,
        faceThreshold: 0.45,
        faceFailMode: 'review',
      }),
    );
  });

  test('values are bounded', async () => {
    await assertFails(updateDoc(company('adminA'), { faceThreshold: 0.1 }));
    await assertFails(updateDoc(company('adminA'), { faceThreshold: 0.85 }));
    await assertFails(updateDoc(company('adminA'), { faceFailMode: 'off' }));
    await assertFails(updateDoc(company('adminA'), { faceRequired: 'yes' }));
  });

  test('a strict company may require up to 0.80', async () => {
    await assertSucceeds(updateDoc(company('adminA'), { faceThreshold: 0.8 }));
  });

  test('the admin cannot rename the company or touch another one', async () => {
    await assertFails(updateDoc(company('adminA'), { name: 'Mine' }));
    await assertFails(updateDoc(company('adminA', 'B'), { faceRequired: true }));
    await assertFails(updateDoc(company('empA'), { faceRequired: true }));
  });

  test('the owner can set them too', async () => {
    await assertSucceeds(updateDoc(company('owner', 'B'), { faceRequired: true }));
    await assertFails(updateDoc(company('owner', 'B'), { faceThreshold: 2 }));
  });
});

describe('attendance face fields', () => {
  const checkIn = (extra = {}) => ({
    userId: 'empA',
    userName: 'empA',
    department: 'HR',
    date: Timestamp.fromMillis(Date.now() - HOUR),
    checkInTime: serverTimestamp(),
    createdAt: serverTimestamp(),
    checkOutTime: null,
    checkInLocation: new GeoPoint(30.05, 31.24),
    status: 'present',
    checkInVerified: false,
    ...extra,
  });
  const rec = (who, id) => doc(db(who), 'companies', 'A', 'attendance', id);

  test('a verified check-in carries the face score and method', async () => {
    await assertSucceeds(
      setDoc(
        rec('empA', 'r1'),
        checkIn({
          checkInVerified: true,
          checkInFaceMethod: 'onDeviceFace',
          checkInFaceScore: 0.72,
        }),
      ),
    );
  });

  test('verified without a face result is refused', async () => {
    await assertFails(setDoc(rec('empA', 'r2'), checkIn({ checkInVerified: true })));
    await assertFails(
      setDoc(
        rec('empA', 'r3'),
        checkIn({ checkInVerified: true, checkInFaceMethod: 'none', checkInFaceScore: 0.9 }),
      ),
    );
  });

  test('scores and methods are bounded', async () => {
    await assertFails(
      setDoc(
        rec('empA', 'r4'),
        checkIn({ checkInFaceMethod: 'onDeviceFace', checkInFaceScore: 3 }),
      ),
    );
    await assertFails(
      setDoc(rec('empA', 'r5'), checkIn({ checkInFaceMethod: 'azure' })),
    );
  });

  test('a failed face check is recorded unverified with its score', async () => {
    await assertSucceeds(
      setDoc(
        rec('empA', 'r6'),
        checkIn({ checkInFaceMethod: 'onDeviceFace', checkInFaceScore: 0.12 }),
      ),
    );
  });

  test('check-out may carry its face result', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'companies', 'A', 'attendance', 'r7'), {
        ...checkIn(),
        checkInTime: Timestamp.fromMillis(Date.now() - 60 * 1000),
        createdAt: Timestamp.now(),
      });
    });
    await assertSucceeds(
      updateDoc(rec('empA', 'r7'), {
        checkOutTime: serverTimestamp(),
        checkOutVerified: true,
        checkOutFaceMethod: 'onDeviceFace',
        checkOutFaceScore: 0.66,
      }),
    );
  });
});
