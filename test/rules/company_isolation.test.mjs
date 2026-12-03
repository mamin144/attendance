// Emulator tests: companies stay apart, one account may belong to
// several companies (users/{uid}.companyIds), and only the owner changes
// membership.
//
// Run from the repo root (Java 21 + firebase-tools):
//   firebase emulators:exec --only firestore --project demo-attendance-rules \
//     "node --test test/rules/company_isolation.test.mjs"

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
  Timestamp,
  arrayUnion,
  collection,
  doc,
  getDoc,
  getDocs,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
} from 'firebase/firestore';

const here = path.dirname(fileURLToPath(import.meta.url));
const rules = readFileSync(path.join(here, '..', '..', 'firestore.rules'), 'utf8');

let env;
const db = (uid) => env.authenticatedContext(uid).firestore();

const people = {
  owner: { role: 'owner' },
  adminA: { role: 'admin', companyIds: ['A'] },
  adminB: { role: 'admin', companyIds: ['B'] },
  empA: { role: 'employee', companyIds: ['A'] },
  empB: { role: 'employee', companyIds: ['B'] },
  both: { role: 'admin', companyIds: ['A', 'B'] },
  legacy: { role: 'admin', companyId: 'A' },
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
        phoneNumber: '0100',
        title: '',
        department: 'HR',
        status: 'active',
        createdAt: Timestamp.now(),
        isOnline: false,
        lastSeenAt: null,
        boundDeviceId: `device-${uid}`,
        ...p,
      });
    }
    for (const c of ['A', 'B']) {
      await setDoc(doc(fs, 'companies', c), { name: `Co ${c}` });
      await setDoc(doc(fs, 'companies', c, 'attendance_sites', 'hq'), {
        name: 'HQ',
      });
    }
  });
});

const membersOf = (uid, c) =>
  getDocs(
    query(collection(db(uid), 'users'), where('companyIds', 'array-contains', c)),
  );

const newUser = (companyIds) => ({
  name: 'New',
  email: 'new@example.com',
  phoneNumber: '',
  title: '',
  department: '',
  role: 'employee',
  status: 'active',
  createdAt: serverTimestamp(),
  isOnline: false,
  lastSeenAt: null,
  companyIds,
});

describe('company data', () => {
  test('a member reads their company, not the other one', async () => {
    await assertSucceeds(getDoc(doc(db('empA'), 'companies', 'A')));
    await assertFails(getDoc(doc(db('empA'), 'companies', 'B')));
    // Admins list every site; the company gate comes first.
    await assertSucceeds(
      getDocs(collection(db('adminA'), 'companies', 'A', 'attendance_sites')),
    );
    await assertFails(
      getDocs(collection(db('adminA'), 'companies', 'B', 'attendance_sites')),
    );
  });

  test('a member of two companies reads both', async () => {
    for (const c of ['A', 'B']) {
      await assertSucceeds(getDoc(doc(db('both'), 'companies', c)));
      await assertSucceeds(
        getDocs(collection(db('both'), 'companies', c, 'attendance_sites')),
      );
    }
  });

  test('the owner reads every company', async () => {
    await assertSucceeds(getDoc(doc(db('owner'), 'companies', 'B')));
  });

  test('a legacy single companyId gives no access until migrated', async () => {
    await assertFails(getDoc(doc(db('legacy'), 'companies', 'A')));
  });
});

describe('users list', () => {
  test('array-contains on own company is allowed', async () => {
    const snap = await assertSucceeds(membersOf('adminA', 'A'));
    const ids = snap.docs.map((d) => d.id).sort();
    // `both` is shared between A and B, so adminA sees them too.
    if (!ids.includes('both') || ids.includes('empB')) {
      throw new Error(`unexpected members: ${ids}`);
    }
  });

  test('listing another company or everyone is refused', async () => {
    await assertFails(membersOf('adminA', 'B'));
    await assertFails(getDocs(collection(db('adminA'), 'users')));
  });

  test('a two-company member lists both', async () => {
    await assertSucceeds(membersOf('both', 'A'));
    await assertSucceeds(membersOf('both', 'B'));
  });

  test('a shared member is readable from both companies', async () => {
    await assertSucceeds(getDoc(doc(db('adminA'), 'users', 'both')));
    await assertSucceeds(getDoc(doc(db('adminB'), 'users', 'both')));
    await assertFails(getDoc(doc(db('adminA'), 'users', 'empB')));
  });

  test('the owner finds an account by email', async () => {
    await assertSucceeds(
      getDocs(
        query(
          collection(db('owner'), 'users'),
          where('email', '==', 'empB@example.com'),
        ),
      ),
    );
  });
});

describe('creating users', () => {
  test('an admin creates only in their own companies', async () => {
    await assertSucceeds(setDoc(doc(db('adminA'), 'users', 'n1'), newUser(['A'])));
    await assertFails(setDoc(doc(db('adminA'), 'users', 'n2'), newUser(['B'])));
    await assertFails(
      setDoc(doc(db('adminA'), 'users', 'n3'), newUser(['A', 'B'])),
    );
  });

  test('the old single companyId shape is refused', async () => {
    const legacy = { ...newUser(['A']), companyId: 'A' };
    delete legacy.companyIds;
    await assertFails(setDoc(doc(db('adminA'), 'users', 'n4'), legacy));
  });

  test('an empty company list is refused', async () => {
    await assertFails(setDoc(doc(db('owner'), 'users', 'n5'), newUser([])));
  });
});

describe('membership changes', () => {
  test('an admin cannot add a company to anyone', async () => {
    await assertFails(
      updateDoc(doc(db('adminA'), 'users', 'empA'), { companyIds: arrayUnion('B') }),
    );
    await assertFails(
      updateDoc(doc(db('adminA'), 'users', 'adminA'), {
        companyIds: arrayUnion('B'),
      }),
    );
  });

  test('a member cannot add a company to themselves', async () => {
    await assertFails(
      updateDoc(doc(db('empA'), 'users', 'empA'), { companyIds: ['A', 'B'] }),
    );
  });

  test('the owner links an account to another company', async () => {
    await assertSucceeds(
      updateDoc(doc(db('owner'), 'users', 'empB'), { companyIds: ['B', 'A'] }),
    );
  });

  test('the owner migrates a legacy companyId', async () => {
    await assertSucceeds(
      updateDoc(doc(db('owner'), 'users', 'legacy'), { companyIds: ['A'] }),
    );
  });

  test('the owner cannot smuggle a role change with membership', async () => {
    await assertFails(
      updateDoc(doc(db('owner'), 'users', 'empA'), {
        companyIds: ['A', 'B'],
        role: 'owner',
      }),
    );
  });

  test('the owner account never joins a company', async () => {
    await assertFails(
      updateDoc(doc(db('owner'), 'users', 'owner'), { companyIds: ['A'] }),
    );
  });
});

describe('admin edits', () => {
  test('an admin edits a member sharing a company', async () => {
    await assertSucceeds(
      updateDoc(doc(db('adminA'), 'users', 'both'), { title: 'Lead' }),
    );
    await assertFails(
      updateDoc(doc(db('adminA'), 'users', 'empB'), { title: 'Lead' }),
    );
  });

  test('an admin cannot edit the owner', async () => {
    await assertFails(
      updateDoc(doc(db('adminA'), 'users', 'owner'), { title: 'x' }),
    );
  });
});
