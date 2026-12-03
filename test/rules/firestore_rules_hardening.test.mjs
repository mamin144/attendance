// Emulator tests for the 2026-11-30 firestore.rules hardening.
//
//   Item 4 — users.assignedSiteIds: admin-managed, never self-editable.
//   Item 5 — system/app_version owner-only + attendance build floor
//            (clientBuildOk).
//   Item 6 — overtime_sessions workflow, no self-approval (admins exempt).
//
// Run (from this folder, Java + firebase-tools installed):
//   npm install
//   npm test
//
// Company data lives under companies/{companyId}/...; every seeded
// account belongs to company 'A'.
//
// The rules file is read from the repo root, so this suite always tests the
// exact file that would be deployed.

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
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

const here = path.dirname(fileURLToPath(import.meta.url));
const rules = readFileSync(path.join(here, '..', '..', 'firestore.rules'), 'utf8');

let env;

const HOUR = 3600 * 1000;
const ts = (msAgo) => Timestamp.fromMillis(Date.now() - msAgo);

const users = {
  admin: { role: 'admin', department: 'HR', name: 'Admin' },
  emp: { role: 'employee', department: 'IT', name: 'Emp' },
  mgr: { role: 'manager', department: 'IT', name: 'Mgr' },
  mgrSales: { role: 'manager', department: 'Sales', name: 'Mgr Sales' },
};

const db = (uid) => env.authenticatedContext(uid).firestore();

async function seed(fn) {
  await env.withSecurityRulesDisabled(async (ctx) => fn(ctx.firestore()));
}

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
  await seed(async (fs) => {
    for (const [uid, u] of Object.entries(users)) {
      await setDoc(doc(fs, 'users', uid), {
        name: u.name,
        email: `${uid}@example.com`,
        phoneNumber: '0100',
        title: 'Engineer',
        department: u.department,
        role: u.role,
        status: 'active',
        createdAt: Timestamp.now(),
        isOnline: false,
        lastSeenAt: null,
        boundDeviceId: `device-${uid}`,
        boundDeviceLabel: 'Phone',
        boundDeviceAt: Timestamp.now(),
        assignedSiteIds: ['site-hq'],
        companyIds: ['A'],
      });
    }
    await setDoc(doc(fs, 'users', 'owner'), {
      name: 'Owner',
      email: 'owner@example.com',
      role: 'owner',
      status: 'active',
    });
    // A brand-new employee that has not bound a device yet.
    await setDoc(doc(fs, 'users', 'fresh'), {
      name: 'Fresh',
      email: 'fresh@example.com',
      phoneNumber: '0100',
      title: 'Engineer',
      department: 'IT',
      role: 'employee',
      status: 'active',
      createdAt: Timestamp.now(),
      isOnline: false,
      lastSeenAt: null,
      assignedSiteIds: ['site-hq'],
      companyIds: ['A'],
    });
    await setDoc(doc(fs, 'system', 'app_version'), {
      minimumBuild: 4,
      forceUpdate: true,
    });
  });
});

// --------------------------------------------------------------- Item 4

describe('Item 4: users.assignedSiteIds', () => {
  test('employee cannot clear their own site binding', async () => {
    await assertFails(updateDoc(doc(db('emp'), 'users', 'emp'), { assignedSiteIds: [] }));
  });

  test('employee cannot add sites to their own binding', async () => {
    await assertFails(
      updateDoc(doc(db('emp'), 'users', 'emp'), { assignedSiteIds: ['site-hq', 'site-x'] }),
    );
  });

  test('employee presence updates still work (regression)', async () => {
    await assertSucceeds(
      updateDoc(doc(db('emp'), 'users', 'emp'), { isOnline: true, lastSeenAt: serverTimestamp() }),
    );
  });

  test('first binding cannot smuggle assignedSiteIds', async () => {
    await assertFails(
      setDoc(
        doc(db('fresh'), 'users', 'fresh'),
        {
          boundDeviceId: 'device-fresh',
          boundDeviceLabel: 'Phone',
          boundDeviceAt: serverTimestamp(),
          assignedSiteIds: [],
        },
        { merge: true },
      ),
    );
  });

  test('first binding with exactly the binding keys still works', async () => {
    await assertSucceeds(
      setDoc(
        doc(db('fresh'), 'users', 'fresh'),
        {
          boundDeviceId: 'device-fresh',
          boundDeviceLabel: 'Phone',
          boundDeviceAt: serverTimestamp(),
        },
        { merge: true },
      ),
    );
  });

  test('admin can assign sites to an employee', async () => {
    await assertSucceeds(
      updateDoc(doc(db('admin'), 'users', 'emp'), { assignedSiteIds: ['site-hq', 'site-b'] }),
    );
  });

  test('admin can clear the binding (= any site)', async () => {
    await assertSucceeds(updateDoc(doc(db('admin'), 'users', 'emp'), { assignedSiteIds: [] }));
  });

  test('admin cannot write an oversized binding list', async () => {
    const tooMany = Array.from({ length: 51 }, (_, i) => `site-${i}`);
    await assertFails(updateDoc(doc(db('admin'), 'users', 'emp'), { assignedSiteIds: tooMany }));
  });

  test('admin can create a user with assigned sites', async () => {
    await assertSucceeds(
      setDoc(doc(db('admin'), 'users', 'new-hire'), {
        name: 'New Hire',
        email: 'new@example.com',
        phoneNumber: '0100',
        title: 'Engineer',
        department: 'IT',
        role: 'employee',
        status: 'active',
        createdAt: serverTimestamp(),
        isOnline: false,
        lastSeenAt: null,
        assignedSiteIds: ['site-hq'],
        companyIds: ['A'],
      }),
    );
  });

  test('manager cannot assign sites (no user-management branch)', async () => {
    await assertFails(updateDoc(doc(db('mgr'), 'users', 'emp'), { assignedSiteIds: [] }));
  });
});

// --------------------------------------------------------------- Item 5

function onlineCheckIn(extra = {}) {
  return {
    userId: 'emp',
    userName: 'Emp',
    department: 'IT',
    date: ts(HOUR),
    checkInTime: serverTimestamp(),
    createdAt: serverTimestamp(),
    checkOutTime: null,
    checkInLocation: new GeoPoint(30.05, 31.24),
    checkInSiteId: 'site-hq',
    checkInSiteName: 'HQ',
    status: 'present',
    checkInVerified: false,
    ...extra,
  };
}

function offlineCheckIn(extra = {}) {
  const ev = ts(10 * 60 * 1000);
  return {
    userId: 'emp',
    userName: 'Emp',
    department: 'IT',
    date: ts(HOUR),
    checkInTime: ev,
    deviceEventTime: ev,
    checkOutTime: null,
    checkInLocation: new GeoPoint(30.05, 31.24),
    checkInSiteId: 'site-hq',
    checkInSiteName: 'HQ',
    status: 'present',
    checkInVerified: false,
    checkOutVerified: false,
    createdAt: serverTimestamp(),
    origin: 'offline',
    deviceCheckInEventId: 'evt-1',
    deviceCheckOutEventId: null,
    deviceCheckOutTime: null,
    ...extra,
  };
}

function checkOut(extra = {}) {
  return {
    checkOutTime: serverTimestamp(),
    checkOutLocation: new GeoPoint(30.05, 31.24),
    checkOutPhotoUrl: null,
    checkOutSiteId: 'site-hq',
    checkOutSiteName: 'HQ',
    checkOutVerified: false,
    ...extra,
  };
}

function offlineCheckOut(extra = {}) {
  const ev = ts(5 * 60 * 1000);
  return {
    checkOutTime: ev,
    deviceCheckOutTime: ev,
    deviceCheckOutEventId: 'evt-out-1',
    checkOutLocation: new GeoPoint(30.05, 31.24),
    checkOutPhotoUrl: null,
    checkOutSiteId: 'site-hq',
    checkOutSiteName: 'HQ',
    checkOutVerified: false,
    checkOutClientBuild: 4,
    ...extra,
  };
}

async function seedOfflineCheckedIn(id) {
  await seed((fs) =>
    setDoc(doc(fs, 'companies', 'A', 'attendance', id), {
      userId: 'emp',
      department: 'IT',
      date: ts(2 * HOUR),
      checkInTime: ts(HOUR),
      createdAt: ts(HOUR),
      checkOutTime: null,
      status: 'present',
      checkInVerified: false,
      origin: 'offline',
      deviceCheckInEventId: 'evt-1',
      deviceCheckOutEventId: null,
      deviceCheckOutTime: null,
    }),
  );
}

async function seedCheckedIn(id = 'emp_1') {
  await seed((fs) =>
    setDoc(doc(fs, 'companies', 'A', 'attendance', id), {
      userId: 'emp',
      department: 'IT',
      date: ts(2 * HOUR),
      checkInTime: ts(HOUR),
      createdAt: ts(HOUR),
      checkOutTime: null,
      status: 'present',
      checkInVerified: false,
      checkInClientBuild: 4,
    }),
  );
}

describe('Item 5: system/app_version is owner-write only', () => {
  test('employee cannot lower/raise the floor', async () => {
    await assertFails(
      setDoc(doc(db('emp'), 'system', 'app_version'), { minimumBuild: 99999 }),
    );
  });

  test('employee cannot point updateUrl elsewhere', async () => {
    await assertFails(
      updateDoc(doc(db('emp'), 'system', 'app_version'), { updateUrl: 'https://evil.example/app.apk' }),
    );
  });

  test('employee cannot delete the policy', async () => {
    await assertFails(deleteDoc(doc(db('emp'), 'system', 'app_version')));
  });

  test('a company admin cannot publish the app-wide policy', async () => {
    await assertFails(
      setDoc(doc(db('admin'), 'system', 'app_version'), { minimumBuild: 5, forceUpdate: true }),
    );
  });

  test('the owner can publish the policy', async () => {
    await assertSucceeds(
      setDoc(doc(db('owner'), 'system', 'app_version'), { minimumBuild: 5, forceUpdate: true }),
    );
  });

  test('the old ticket counter is closed (dead feature)', async () => {
    await assertFails(setDoc(doc(db('emp'), 'system', 'ticketCounter'), { counter: 1 }));
  });
});

describe('Item 5: attendance build floor (clientBuildOk)', () => {
  test('online check-in at the floor succeeds', async () => {
    await assertSucceeds(
      setDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_a'), onlineCheckIn({ checkInClientBuild: 4 })),
    );
  });

  test('online check-in below the floor fails', async () => {
    await assertFails(
      setDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_b'), onlineCheckIn({ checkInClientBuild: 3 })),
    );
  });

  test('online check-in from an old build (no stamp) fails', async () => {
    await assertFails(setDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_c'), onlineCheckIn()));
  });

  test('a string build is not accepted', async () => {
    await assertFails(
      setDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_d'), onlineCheckIn({ checkInClientBuild: '99' })),
    );
  });

  test('forceUpdate:false switches the floor off', async () => {
    await seed((fs) => setDoc(doc(fs, 'system', 'app_version'), { minimumBuild: 4, forceUpdate: false }));
    await assertSucceeds(setDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_e'), onlineCheckIn()));
  });

  test('no policy document means no floor', async () => {
    await seed((fs) => deleteDoc(doc(fs, 'system', 'app_version')));
    await assertSucceeds(setDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_f'), onlineCheckIn()));
  });

  test('online check-out at the floor succeeds', async () => {
    await seedCheckedIn();
    await assertSucceeds(
      updateDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1'), checkOut({ checkOutClientBuild: 4 })),
    );
  });

  test('online check-out below the floor fails', async () => {
    await seedCheckedIn();
    await assertFails(
      updateDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1'), checkOut({ checkOutClientBuild: 3 })),
    );
  });

  test('online check-out cannot reuse the check-in stamp (old build)', async () => {
    // The record already carries checkInClientBuild: 4, but an old build
    // sends no checkOutClientBuild: it must still be refused.
    await seedCheckedIn();
    await assertFails(updateDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1'), checkOut()));
  });

  test('offline check-in upload at the floor succeeds', async () => {
    await assertSucceeds(
      setDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1700000000000'), offlineCheckIn({ checkInClientBuild: 4 })),
    );
  });

  test('offline check-in cannot claim face verification (D-01)', async () => {
    await assertFails(
      setDoc(
        doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1700000000002'),
        offlineCheckIn({ checkInClientBuild: 4, checkInVerified: true }),
      ),
    );
  });

  test('offline check-in may carry a real face match', async () => {
    await assertSucceeds(
      setDoc(
        doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1700000000003'),
        offlineCheckIn({
          checkInClientBuild: 4,
          checkInVerified: true,
          checkInFaceMethod: 'onDeviceFace',
          checkInFaceScore: 0.83,
        }),
      ),
    );
  });

  test('offline check-out may carry a real face match', async () => {
    await seedOfflineCheckedIn('emp_1700000000004');
    await assertSucceeds(
      updateDoc(
        doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1700000000004'),
        offlineCheckOut({
          checkOutVerified: true,
          checkOutFaceMethod: 'onDeviceFace',
          checkOutFaceScore: 0.77,
        }),
      ),
    );
  });

  test('offline check-out cannot claim verification without a score', async () => {
    await seedOfflineCheckedIn('emp_1700000000005');
    await assertFails(
      updateDoc(
        doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1700000000005'),
        offlineCheckOut({ checkOutVerified: true, checkOutFaceMethod: 'onDeviceFace' }),
      ),
    );
  });

  test('offline check-out with a review result stays unverified', async () => {
    await seedOfflineCheckedIn('emp_1700000000006');
    await assertSucceeds(
      updateDoc(
        doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1700000000006'),
        offlineCheckOut({ checkOutFaceMethod: 'onDeviceFace', checkOutFaceScore: 0.12 }),
      ),
    );
  });

  test('offline check-in upload from an old build fails', async () => {
    await assertFails(
      setDoc(doc(db('emp'), 'companies', 'A', 'attendance', 'emp_1700000000001'), offlineCheckIn()),
    );
  });
});

// --------------------------------------------------------------- Item 6

function overtimeStart(extra = {}) {
  return {
    userId: 'emp',
    userName: 'Emp',
    department: 'IT',
    date: ts(HOUR),
    startTime: serverTimestamp(),
    endTime: null,
    hours: 0,
    reason: 'Release',
    status: 'in_progress',
    startLocation: new GeoPoint(30.05, 31.24),
    startSiteName: 'HQ',
    endLocation: null,
    endSiteName: null,
    reviewedBy: null,
    reviewedAt: null,
    reviewNote: null,
    createdAt: serverTimestamp(),
    ...extra,
  };
}

async function seedOvertime(id, data) {
  await seed((fs) =>
    setDoc(doc(fs, 'companies', 'A', 'overtime_sessions', id), {
      userId: 'emp',
      userName: 'Emp',
      department: 'IT',
      date: ts(3 * HOUR),
      startTime: ts(2 * HOUR),
      endTime: null,
      hours: 0,
      reason: 'Release',
      status: 'in_progress',
      startLocation: new GeoPoint(30.05, 31.24),
      startSiteName: 'HQ',
      endLocation: null,
      endSiteName: null,
      reviewedBy: null,
      reviewedAt: null,
      reviewNote: null,
      createdAt: ts(2 * HOUR),
      ...data,
    }),
  );
}

const endPayload = (extra = {}) => ({
  endTime: serverTimestamp(),
  hours: 2,
  status: 'pending',
  endLocation: new GeoPoint(30.05, 31.24),
  endSiteName: 'HQ',
  ...extra,
});

const review = (uid, status = 'approved') => ({
  status,
  reviewedBy: uid,
  reviewedAt: serverTimestamp(),
  reviewNote: 'ok',
});

describe('Item 6: overtime workflow', () => {
  test('employee starts a session (regression)', async () => {
    await assertSucceeds(setDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot1'), overtimeStart()));
  });

  test('employee cannot create a session already pending', async () => {
    await assertFails(
      setDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot2'), overtimeStart({ status: 'pending', hours: 8 })),
    );
  });

  test('employee cannot create a session already approved', async () => {
    await assertFails(
      setDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot3'), overtimeStart({ status: 'approved' })),
    );
  });

  test('employee cannot route the request to another department', async () => {
    await assertFails(
      setDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot4'), overtimeStart({ department: 'Sales' })),
    );
  });

  test('employee ends own session -> pending (regression)', async () => {
    await seedOvertime('ot5', {});
    await assertSucceeds(updateDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot5'), endPayload()));
  });

  test('employee cannot claim more hours than really elapsed', async () => {
    await seedOvertime('ot6', {});
    await assertFails(updateDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot6'), endPayload({ hours: 10 })));
  });

  test('employee cannot end straight into approved', async () => {
    await seedOvertime('ot7', {});
    await assertFails(
      updateDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot7'), endPayload({ status: 'approved' })),
    );
  });

  test('employee cannot self-approve a pending session', async () => {
    await seedOvertime('ot8', { status: 'pending', hours: 2, endTime: ts(0) });
    await assertFails(
      updateDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot8'), { status: 'approved' }),
    );
    await assertFails(updateDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot8'), review('emp')));
  });

  test('employee cannot inflate hours after submitting', async () => {
    await seedOvertime('ot9', { status: 'pending', hours: 2, endTime: ts(0) });
    await assertFails(updateDoc(doc(db('emp'), 'companies', 'A', 'overtime_sessions', 'ot9'), { hours: 12 }));
  });

  test('same-department manager approves', async () => {
    await seedOvertime('ot10', { status: 'pending', hours: 2, endTime: ts(0) });
    await assertSucceeds(updateDoc(doc(db('mgr'), 'companies', 'A', 'overtime_sessions', 'ot10'), review('mgr')));
  });

  test('same-department manager rejects', async () => {
    await seedOvertime('ot11', { status: 'pending', hours: 2, endTime: ts(0) });
    await assertSucceeds(
      updateDoc(doc(db('mgr'), 'companies', 'A', 'overtime_sessions', 'ot11'), review('mgr', 'rejected')),
    );
  });

  test('other-department manager cannot decide', async () => {
    await seedOvertime('ot12', { status: 'pending', hours: 2, endTime: ts(0) });
    await assertFails(
      updateDoc(doc(db('mgrSales'), 'companies', 'A', 'overtime_sessions', 'ot12'), review('mgrSales')),
    );
  });

  test('reviewer cannot attribute the decision to someone else', async () => {
    await seedOvertime('ot13', { status: 'pending', hours: 2, endTime: ts(0) });
    await assertFails(updateDoc(doc(db('mgr'), 'companies', 'A', 'overtime_sessions', 'ot13'), review('admin')));
  });

  test('reviewer cannot change hours while approving', async () => {
    await seedOvertime('ot14', { status: 'pending', hours: 2, endTime: ts(0) });
    await assertFails(
      updateDoc(doc(db('mgr'), 'companies', 'A', 'overtime_sessions', 'ot14'), { ...review('mgr'), hours: 9 }),
    );
  });

  test('a decided session cannot be decided again', async () => {
    await seedOvertime('ot15', { status: 'approved', hours: 2, endTime: ts(0), reviewedBy: 'admin', reviewedAt: ts(0) });
    await assertFails(
      updateDoc(doc(db('mgr'), 'companies', 'A', 'overtime_sessions', 'ot15'), review('mgr', 'rejected')),
    );
  });

  test('an in-progress session cannot be approved', async () => {
    await seedOvertime('ot16', {});
    await assertFails(updateDoc(doc(db('admin'), 'companies', 'A', 'overtime_sessions', 'ot16'), review('admin')));
  });

  test('admin approves', async () => {
    await seedOvertime('ot17', { status: 'pending', hours: 2, endTime: ts(0) });
    await assertSucceeds(updateDoc(doc(db('admin'), 'companies', 'A', 'overtime_sessions', 'ot17'), review('admin')));
  });

  test('a manager cannot approve their own overtime', async () => {
    await seedOvertime('ot18', { userId: 'mgr', userName: 'Mgr', status: 'pending', hours: 2, endTime: ts(0) });
    await assertFails(updateDoc(doc(db('mgr'), 'companies', 'A', 'overtime_sessions', 'ot18'), review('mgr')));
  });

  test('an admin may approve their own overtime (owner decision)', async () => {
    await seedOvertime('ot19', { userId: 'admin', userName: 'Admin', status: 'pending', hours: 2, endTime: ts(0) });
    await assertSucceeds(updateDoc(doc(db('admin'), 'companies', 'A', 'overtime_sessions', 'ot19'), review('admin')));
  });

  test('an admin still cannot approve an in_progress session', async () => {
    await seedOvertime('ot20', { userId: 'admin', userName: 'Admin' });
    await assertFails(updateDoc(doc(db('admin'), 'companies', 'A', 'overtime_sessions', 'ot20'), review('admin')));
  });
});
