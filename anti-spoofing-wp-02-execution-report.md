# WP-02 Execution Report — Verification Semantics and Evidence Model

**Status:** COMPLETE (implementation + tests + analysis), awaiting explicit owner authorization before WP-03.
**Scope executed:** WP-02 only.
**Date:** 2026-11-11.
**Branch / HEAD:** `ios-pwa` / `59fbea70ff4b1df6d79b895a858265ab4fed5c12` (`fix localization from ltr`), unchanged.
**Commits / pushes / deploys / migrations / backfills:** none.

---

## 1. Objective and authorization

WP-02's objective, as narrowed by the owner, was to **stop the attendance feature from claiming face verification it never performed**:

- `checkInVerified` / `checkOutVerified` mean **face verification only** (Option C, D-01). They must never be reinterpreted as GPS, geofence, presence, or attendance validity.
- **Both booleans must remain `false` on every active client path.** Face *detection* may never produce `true`.
- Distinguish `not_attempted` / `failed` / `verified` (reserved) without inferring state from a stored `false` (D-01a).
- Define a verification-method concept without labeling GPS/geofence/QR/ordinary capture as face verification (D-01b).
- Admin UI must separate attendance status from verification status (D-01c).
- `checkOutVerified == true` is invalid when the checkout time is absent (D-01d).
- Retire detection-only Face Verification now; do not reactivate; do not invent recognition/liveness (D-12).
- Preserve historical data; no rewrite, migration, or backfill (D-04).
- No payroll implementation; document that `pending_review` is not payroll-eligible until approved (D-03).
- `hasOnly` rules tightening is approved in direction but **not authorized now** (D-01e).

The work stayed inside those boundaries. No server-owned Presence fields were added (deferred to WP-03), `firestore.rules` was not edited, and no permission was tightened.

---

## 2. Owner decisions applied

| Decision | How WP-02 applied it | Evidence |
|---|---|---|
| **D-01 / Option C** | Booleans now documented and written as face-verification-only. GPS site validation is explicitly not verification. | `attendance_record.dart:4–59`, `attendance_service.dart:20–31`, `:173–201` |
| **D-03 (payroll)** | No payroll code added. Policy recorded here: a `needs_review`/pending row is not payroll-eligible until approved. Repo-wide search found **no payroll consumer** and **no `pending_review` token**. | repo-wide Dart search (0 hits); no `functions/` directory |
| **D-04 (history)** | Historical rows are never rewritten. `fromFirestore` reads stored values as-is and yields `unknownLegacy` local state. | `attendance_record.dart:130–150`, `:168–176` |
| **D-01a** | Added local, non-persisted `AttendanceVerificationState { unknownLegacy, notAttempted, failed, verified }`. A stored `false` is never classified as `not_attempted`. | `attendance_record.dart:11–59` |
| **D-01b** | Added `AttendanceVerificationMethod { none }`. Only `none` exists; GPS/geofence/QR/photo are explicitly not methods. Nothing new is persisted. | `attendance_record.dart:32–37` |
| **D-01c** | Employee history card and admin review grid show verification on a separate line from attendance status, localized AR + EN. | `attendance_tab.dart:888–935`, `attendance_review_view.dart:423–428`, `:455–459` |
| **D-01d** | `ensureVerificationEvidenceSane` rejects a verified claim (legacy `true` or local `verified`) without the matching punch time. Covered by tests. | `attendance_service.dart:173–201`; tests 8–10 |
| **D-01e** | Not implemented. Recorded as deferred after WP-03. No `firestore.rules` change. | §18 |
| **D-12 (retire face verification)** | Face code preserved, detection-only; `_requirePhoto = false`; `verifying` status marked retired; no recognition/liveness added. | `attendance_service.dart:88–94`, `:360–372`, `attendance_state.dart:9` |

---

## 3. Files changed

14 existing files were modified. **No new source or test file was created.** The only new artifact is this report.

| File | Change (stat) | Purpose |
|---|---|---|
| `lib/features/attendance/model/attendance_record.dart` | +79 / −? | Verification enums + value object, non-persisted fields, serialization boundary |
| `lib/features/attendance/service/attendance_service.dart` | +152 | Honest writers, invariant guard, local-state carry-over, retired-face docs |
| `lib/features/attendance/cubit/attendance_state.dart` | +66 | Retired `verifying`; legacy getters documented as non-verification |
| `lib/features/attendance/view/attendance_tab.dart` | +195 | Separate verification lines in history card + state label helper |
| `lib/features/attendance/review/view/attendance_review_view.dart` | +71 | Verification row + retired-policy note in evidence grid |
| `lib/l10n/app_en.arb` / `app_ar.arb` | +62 / +60 | 8 verification keys each |
| `lib/l10n/app_localizations.dart` / `_en.dart` / `_ar.dart` | regenerated | `flutter gen-l10n` output |
| `test/attendance/clock_integrity_test.dart` | +169 | Updated expectations + 11-test WP-02 group |
| `test/attendance/attendance_logic_test.dart` | +11 | Fake-flow verification assertions |
| `test/attendance/attendance_tab_test.dart` | +27 | Status/verification separation widget test |
| `test/attendance/fake_attendance_service.dart` | +54 | Fake writers now `false` + `notAttempted` |

**Not changed:** `firestore.rules`, `attendance_tx_store.dart`, `attendance_review_apply.dart`, `report_builder.dart`, payroll files (none exist), Firebase Storage code.

> `firestore.rules` appears in `git status` with a **pre-existing 56-line user modification** (no `hasOnly`, `verification`, or `presence` tokens). WP-02 made **no edit** to it.

---

## 4. Verification semantics model

`attendance_record.dart` now defines a local value object that is **never persisted**:

| State | Meaning | Produced by |
|---|---|---|
| `unknownLegacy` | Row read from storage; verification history unknown. Default for every persisted row. | `fromFirestore` / default constructor |
| `notAttempted` | No face verification was attempted. | Every active client punch |
| `failed` | An attempt was made and did not pass. | Reserved; unreachable today |
| `verified` | A real face-verification result. | Reserved; unreachable in WP-02, never produced by detection |

- `AttendanceVerification.notAttempted()` is the only factory active paths use (`attendance_record.dart:49–52`).
- `isVerified` is true **only** for `state == verified` (`:54–55`); it is never derived from a stored boolean.
- `checkInVerification` / `checkOutVerification` are threaded through the constructor, `copyWith`, and `props`, but are **excluded from `toFirestore`** (`:168–176`). A regression test asserts this (§13).
- `AttendanceVerificationMethod { none }` exists to prevent GPS/geofence/QR from being labeled face verification later; no other method is defined.

---

## 5. Writer inventory and enforcement

| Path | File / line | Value written | Notes |
|---|---|---|---|
| Online check-in | `attendance_service.dart:419` | `checkInVerified: false`, `checkInVerification: notAttempted` | `checkInWriteMap` spreads `toFirestore()` (`:225–229`), so `checkOutVerified` is also `false` |
| Online check-out payload | `attendance_service.dart:248` | `'checkOutVerified': false` | `checkOutWriteMap` is an explicit minimal map |
| Online check-out record | `attendance_service.dart:523–524` | `checkOutVerified: false`, `checkOutVerification: notAttempted` | Returned record |
| Offline check-in | `attendance_tx_store.dart:102–103` | `checkInVerified: false`, `checkOutVerified: false` | Unchanged; already honest |
| Offline check-out | `attendance_tx_store.dart:123` | `checkOutVerified: false` | Unchanged |
| Admin review apply | `attendance_review_apply.dart` | inherits `false` | Unchanged; tests assert `false` |

**Enforcement beyond convention:**

1. `ensureVerificationEvidenceSane(record)` (`attendance_service.dart:173–201`) throws when a verified claim exists without the matching punch time. Called before the check-in write (`:427`) and before the check-out update (`:529`).
2. A **source-level tripwire test** scans every `.dart` file under `lib/features/attendance` for `checkInVerified|checkOutVerified … : true` and fails if any appears.
3. A **read-only security trace** (§15) found zero `true` writes and zero constructors of `AttendanceVerificationState.verified` in `lib`.

No active client path writes `true`, and no face-detection result is connected to a verification flag.

---

## 6. Reader / consumer inventory

- The persisted booleans are read in exactly one place: `attendance_record.dart:143–144` (`fromFirestore`), and returned by the legacy getters in `attendance_state.dart:218`, `:223`.
- **No UI, report, payroll, or approval consumer reads those getters** (repo-wide search). The getters are documented as *not* a verification result (`attendance_state.dart:213–223`).
- The employee/admin UI reads the **local** `AttendanceVerification` state instead, so a persisted legacy `true` is never presented as "verified".
- No `report_builder` verification consumer exists; reporting totals are untouched.

---

## 7. Check-in, check-out, and offline paths

- **Check-in:** resolves the nearest active GPS site, writes through `checkInWriteMap` with server-stamped times, `checkInVerified: false`, local `notAttempted`. Returned saved record carries the local state forward via `copyWith` (`:441–447`) so a fresh punch is not mislabeled `unknownLegacy`.
- **Check-out:** validates the record, writes only the `checkOutWriteKeys` allowlist, sets `checkOutVerified: false` and local `notAttempted`. Returned saved record carries both local states (`:553–561`).
- **Offline:** the transaction store already wrote `false`; no change needed. Review-apply payloads inherit `false`.
- **Face path:** `_requirePhoto = false` bypasses capture entirely. If re-enabled for a photo-policy experiment, the face step is detection-only (`MockAzureFaceApi.detectFaces` / `_detectFacesReal`) and never sets a flag.

---

## 8. Admin and review UI separation (D-01c)

- **Employee history card** (`attendance_tab.dart:888–905`): prints `Check-in verification: <state>` and, when a checkout exists, `Check-out verification: <state>` on their own lines. The attendance status badge (`:910`) remains a separate element.
- `_verificationStateLabel` (`:917–935`) maps each local state to a localized label. `verified` is only shown when the model state really is `verified`; it is never inferred from a stored boolean.
- **Admin review evidence grid** (`attendance_review_view.dart:423–428`) adds `Face verification: Not attempted` as its own row and a retired-policy note (`:455–459`). Attendance evidence (site, radius, coordinates, attempts, photo) is unchanged.
- Labels are localized in **English and Arabic**; `flutter gen-l10n` regenerated all three localization outputs successfully.

---

## 9. Localization

8 new keys were added to both ARB files and are consistent across AR/EN:

`attendanceVerificationLabel`, `attendanceVerificationCheckIn`, `attendanceVerificationCheckOut`, `attendanceVerificationNotAttempted`, `attendanceVerificationFailed`, `attendanceVerificationVerified`, `attendanceVerificationUnknownLegacy`, `attendanceVerificationRetiredNote`.

`flutter gen-l10n` completed without error and updated `app_localizations.dart`, `_en.dart`, and `_ar.dart` (verified: 8 getters present in both locale classes).

---

## 10. Historical data handling (D-04)

- **Conceptual class:** every pre-WP-02 row is `legacy_unverified` — the stored booleans were not backed by a real face check.
- **No rewrite, migration, or backfill was run.** Production data was not touched.
- **Representation limitation:** the persisted document cannot store `legacy_unverified` without a schema/rules change, which is out of scope. Therefore the distinction lives only in memory:
  - `fromFirestore` yields `unknownLegacy` regardless of whether the stored boolean is `false` or `true`.
  - A stored legacy `true` is **never** converted to `verified`, and no UI reads it as verification.
  - A future row `true` (none produced now) would still be read as `unknownLegacy`.
- Historical storage keeps its original bytes; active write paths cannot rewrite old rows because check-out uses a minimal allowlist and review-apply uses explicit `false` payloads.

---

## 11. Payroll and downstream policy (D-03)

- **Policy recorded:** an attendance row pending review is **not payroll-eligible until approved**. Approval is an admin action; WP-02 does not implement payroll.
- **Repo finding:** a repo-wide Dart search for `payroll` and `pending_review` returned **0 matches**, and there is **no `functions/` directory**. No payroll integration exists to change or break.
- WP-02 therefore documents the policy and leaves payroll to a future, separately authorized work package.

---

## 12. Face-verification retirement (D-12)

- Face verification is retired as a **verification** mechanism. The preserved code is a **presence-only detector**: it answers "is a face in frame?", not "who is this?".
- `_requirePhoto` remains `false` (GPS-only policy). The camera/face code is preserved, not deleted; `MockAzureFaceApi` and `_detectFacesReal` are untouched in behaviour.
- `AttendanceStatus.verifying` is retained for compile compatibility but documented as **retired** (`attendance_state.dart:9`).
- No face recognition, liveness, enrollment, or biometric store was added. The retired status is never treated as a success signal.

---

## 13. Automated tests

### 13.1 Focused run — 95/95 passed

Command:
```
flutter test test/attendance/clock_integrity_test.dart \
  test/attendance/attendance_logic_test.dart \
  test/attendance/attendance_tab_test.dart \
  test/attendance/offline/attendance_review_apply_test.dart \
  test/attendance/offline/offline_sync_test.dart
```
Result: **95 passed, 0 failed.**

### 13.2 New WP-02 tests (12)

11 unit tests in `clock_integrity_test.dart` (`verification honesty (WP-02)`):

1. check-in payload never claims face verification
2. check-out payload never claims face verification
3. no active attendance writer hard-codes a true flag (source tripwire)
4. verification defaults to unknown legacy with no method
5. a persisted legacy true is not reinterpreted as verified
6. copyWith updates verification independently
7. local verification state is never serialized
8. verified check-in requires a check-in time
9. verified check-out requires a check-out time
10. legacy checkOutVerified true without a checkout is invalid
11. an honest not-attempted record passes the invariant

1 widget test in `attendance_tab_test.dart`:

12. history separates verification from attendance status

### 13.3 Updated existing expectations

- `clock_integrity_test.dart`: helper no longer sets `checkInVerified: true`; payload assertions now `isFalse`.
- `attendance_logic_test.dart`: fake check-in/out assert `isFalse` + `notAttempted`.
- `fake_attendance_service.dart`: fake writers now `false` + `notAttempted`.

### 13.4 Full attendance suite — 494 passed / 39 failed

Command: `flutter test test/attendance`

- **494 passed** (WP-01 baseline: 482; the +12 are the new WP-02 tests).
- **39 failed**, all in the **same three pre-existing files** as WP-01, all attributable to the known `localizationsDelegates` / leak-tracking harness gap:
  - `test/attendance/offline/offline_login_view_test.dart`
  - `test/attendance/reports/reports_view_test.dart`
  - `test/attendance/tracking/tracking_view_test.dart`

No WP-02 file appears in the failure list; **zero new failures**.

---

## 14. Static analysis

Command: `flutter analyze`

- **0 errors.**
- **3 warnings**, all pre-existing and outside WP-02 scope:
  - unused import in `lib/features/overtime/cubit/overtime_cubit.dart:3`
  - unused import in `lib/features/overtime/view/overtime_view.dart:3`
  - unused local `manager` in `test/tasks/tasks_scenarios_test.dart:140`
- **124 infos**, all pre-existing (`avoid_print`, file-naming, deprecation), none introduced by WP-02.
- Total: 127 issues. Exit code 1 is due solely to pre-existing warnings/infos, not errors.

`git diff --check`: **exit 0** (no whitespace errors; only benign LF→CRLF notices).

---

## 15. Security trace (second, read-only pass)

The trace enumerated every path that could produce a `true` verification value:

1. **Literal `true` writes:** search of `lib` for `checkInVerified|checkOutVerified … : true` → **0 matches**.
2. **Verified-state constructors:** search for `AttendanceVerificationState.verified` → only 4 references:
   - `attendance_tab.dart:930` — display label (read-only switch).
   - `attendance_record.dart:55` — `isVerified` comparison.
   - `attendance_service.dart:185`, `:195` — the guard comparisons that **reject** an orphan claim.
   No code constructs a `verified` value.
3. **All boolean occurrences in `lib`:** 28, confined to service (docs, guard reads, allowlist, `false` writers), `attendance_tx_store.dart` (`false`), the model (fields/defaults/`fromFirestore`/`toFirestore`/`copyWith`/`props`), and the state getters.
4. **Active writers:** check-in `false`, check-out `false`, offline `false`, review-apply inherits `false`.
5. **Face detection:** cannot reach a verification flag; gated off by `_requirePhoto = false`.

**Conclusion:** no active client path can produce `true`; the only `true`-capable surface is a direct SDK write, which WP-02 deliberately leaves to D-01e/WP-03.

---

## 16. Acceptance matrix

| Criterion | Requirement | Status | Evidence |
|---|---|---|---|
| **AC-16** | `checkInVerified`/`checkOutVerified` mean face verification only; new writes honest | **SATISFIED** | Enums + docs; all writers `false`; tripwire test; security trace §15 |
| **AC-15** | Historical records and reporting remain compatible | **SATISFIED (no migration run)** | `fromFirestore` compatibility; no rewrite; no reporting consumer changed; §10 |
| **AC-10** | Client booleans cannot determine approval | **NOT SATISFIED IN WP-02 — deferred to WP-03** | No approval function exists; requires server-owned presence + `hasOnly` (D-01e) |
| WP-02-D01 | Booleans false on every active client path | **SATISFIED** | Writers §5; focused + full tests; tripwire |
| WP-02-D01a | Distinguish not_attempted/failed/verified without inferring from `false` | **SATISFIED (local only)** | `unknownLegacy` default; persisted fields deferred (§18) |
| WP-02-D01b | Verification-method concept; GPS/geofence/QR excluded | **SATISFIED** | `AttendanceVerificationMethod { none }` |
| WP-02-D01c | UI separates attendance vs verification; AR + EN | **SATISFIED** | History card + review grid + 8 localized keys |
| WP-02-D01d | `checkOutVerified == true` invalid without checkout time | **SATISFIED** | Guard + tests 8–10 |
| WP-02-D04 | Historical data preserved; no rewrite | **SATISFIED** | §10; no migration/backfill run |
| WP-02-D12 | Face verification retired; detection never `true` | **SATISFIED** | §12; `_requirePhoto = false` |
| WP-02-D03 | No payroll implementation; policy documented | **SATISFIED** | §11; 0 payroll consumers |

---

## 17. Not tested / limitations / residual risk

- **Rules not exercised:** Firestore Rules cannot run in a Dart test. The client half is pinned; the suppression of a forged direct-SDK `true` is **not** fixed (D-01e, WP-03).
- **Persistence of D-01a/D-01b:** the richer verification state/method exists only in memory because persisting it needs schema + rules changes that were out of scope. It cannot survive a reload.
- **Historical representation:** `legacy_unverified` cannot be stored; it is inferred in memory. A stored legacy `true` remains `true` in Firestore but is never displayed as verified.
- **Pre-existing suite failures:** 39 failures across `offline_login_view_test.dart`, `reports_view_test.dart`, `tracking_view_test.dart` are unchanged and unrelated to WP-02.
- **Payroll semantics:** documented, not enforced; no consumer exists.
- **Residual risk:** a determined user with direct SDK access can still write `true` until WP-03/D-01e. WP-02 removes the *app's* false claim, not the *storage* attack surface.

---

## 18. Deferred work

| Item | Why deferred | Unblocked by |
|---|---|---|
| Persist verification state + method (D-01a/D-01b) | Requires new schema fields and Rules changes expressly forbidden in WP-02 | WP-03 schema + approved rules work |
| Persist/represent `legacy_unverified` (D-04) | Requires migration/rewrite, explicitly out of scope | Separate, authorized migration |
| `hasOnly` / reject forged `true` (D-01e / AC-10) | Approved in direction, not authorized now; needs server-side admin-review replacement | After WP-03 |
| Payroll eligibility enforcement (D-03) | No payroll code exists; policy only | Future payroll work package |

---

## 19. Git baseline, verification, and stop statement

**Baseline (unchanged):**
- Branch: `ios-pwa`
- HEAD: `59fbea70ff4b1df6d79b895a858265ab4fed5c12`
- Nothing committed, pushed, deployed, or migrated.

**Verification performed:**
- Focused WP-02 suite: **95/95 passed**.
- Full attendance suite: **494 passed / 39 failed** (same 3 pre-existing files; +12 passes, 0 new failures).
- `flutter analyze`: **0 errors**, 3 pre-existing warnings, 124 pre-existing infos.
- `git diff --check`: **exit 0**.
- Second read-only security trace: no `true`-capable active path.
- `firestore.rules`: not edited by WP-02 (pre-existing user modification left untouched).

**Deliverable:** exactly one new file, `anti-spoofing-wp-02-execution-report.md`. No new source or test files.

**STOP.** WP-02 is closed at this point. No WP-03 work, no further code, rules, data, payroll, or deployment change has been started. Explicit owner authorization is required before any next step.
