# WP-02 — Verification Semantics and Evidence Model

## Read-Only Review and Owner Decision Package

| Field | Value |
| --- | --- |
| Artifact | `anti-spoofing-wp-02-review-owner-decisions.md` |
| Date | 2026-11-11 |
| Repository | `D:\Default Project\Attendance-main` |
| Branch | `ios-pwa` |
| HEAD | `59fbea70ff4b1df6d79b895a858265ab4fed5c12` |
| Mode | **READ-ONLY** — analysis only |
| Terminal state | **STOPPED** pending owner decisions; no WP-02 implementation started |
| Supersedes | Nothing. This document is additive to Phase 0, Phase 1, and the WP-01 report. |

---

## 1. Document control and read-only statement

### 1.1 Purpose

This document answers one question and only one question:

> **What do `checkInVerified` / `checkOutVerified` currently mean, what evidence actually exists behind them, and what must the owner decide before WP-02 changes any code?**

It is a **review and decision package**, not an implementation plan of record and not an approval. Every finding is labeled. Every owner decision is left **OPEN**.

### 1.2 What this document is not

- It is **not** a WP-02 implementation.
- It is **not** a WP-03 (backend) design.
- It does **not** approve any owner decision.
- It does **not** assert that face verification exists, works, or should be revived.
- It does **not** inspect, infer, or describe any real biometric data.

### 1.3 Read-only guarantees

| Area | Touched? | Evidence |
| --- | --- | --- |
| `lib/` source | **No** | Only read |
| `test/` | **No** | Only read |
| `lib/l10n/*.arb` | **No** | Only read |
| `firestore.rules` | **No** | Only read |
| `firebase.json` / Firebase config | **No** | Only read |
| Firestore database | **No** | No writes, no emulator run |
| Dependencies / `pubspec.*` | **No** | Not modified |
| Migrations / codegen | **No** | Not run |
| Git commit / branch / push / deploy | **No** | See §20 |
| New files | **Exactly one** | This document |

### 1.4 Stop rule

This review stops after §20. No WP-02 code, rules, tests, or data changes are authorized by this document. No WP-03 work is authorized by this document.

---

## 2. Scope, method, and evidence standard

### 2.1 Questions in scope

1. Every writer and reader of `checkInVerified` and `checkOutVerified`.
2. Every adjacent evidence field: location, photo, accuracy, distance, site snapshot, offline event markers, review-request evidence, review decisions.
3. Whether the current Firestore Rules can *derive* verification truth or only *type-check* a client claim.
4. Whether any face-verification capability is actually present and reachable in the repository.
5. The minimum evidence model WP-02 can adopt, and the decisions only the owner can make.

### 2.2 Method

| Step | Action |
| --- | --- |
| 1 | Read Phase 0 audit, Phase 1 plan, and WP-01 report in full |
| 2 | Repo-wide search for both booleans (production, tests, docs, rules) |
| 3 | Full read of every writer and reader file |
| 4 | Line-level trace of the four Rules branches that accept attendance writes |
| 5 | Trace of offline capture → queue → sync → review-request → review-apply |
| 6 | Trace of report/anomaly aggregation for any verification dimension |
| 7 | Git baseline capture, then final verification in §20 |

### 2.3 Evidence standard

| Label | Meaning |
| --- | --- |
| **[CONFIRMED]** | Observable in the current tree at the cited `file:line`. Reproducible by reading. |
| **[PROPOSED]** | A design option or test proposed by this review. Not implemented. |
| **[UNKNOWN]** | Not determinable from the repository; requires console, production data, or an owner statement. |
| **[BLOCKED]** | Cannot proceed without an external prerequisite (backend, billing, console access, device). |
| **[OWNER DECISION]** | A business/risk call reserved to the owner. **Never marked approved in this document.** |

### 2.4 Known limitations of this review

- No Flutter test run, no emulator/device run, no Rules emulator run in this pass.
- No Firebase Console access: billing plan, App Check enforcement, and Play Integrity/App Attest state remain **[UNKNOWN]**.
- No production data sampling: the true proportion of historical rows with `checkInVerified: true` is **[UNKNOWN]**, though the code path implies it is effectively all successful online check-ins.
- Payroll consumption of Firestore is outside the repo **[UNKNOWN]**.

---

## 3. Skills used

Skills were selected by category and applied to concrete sections. No skill was loaded and left unused.

| Skill | Category | Applied to | Concrete contribution | Limits encountered |
| --- | --- | --- | --- | --- |
| `flutter-expert` | Flutter / Dart | §5, §6, §7, §10, §17 | Dart null-safety/default semantics (`as bool? ?? false`), `copyWith`/`Equatable` propagation, widget-consumer trace | No analyzer run permitted (read-only) |
| `firebase` | Firebase / Firestore | §8, §9, §12, §18 | Rules-branch reasoning, `hasOnly` allowlist analysis, server-vs-client authority, App Check/attestation framing | Generic Firebase guidance; no Firestore-Rules-specific skill exists in the catalog |
| `007` | Security review | §11, §15, §16, §19 | Threat modeling of trust boundaries, attack preconditions, "detective vs preventive" control classification | — |
| `cc-skill-security-review` | Security review | §8, §11, §15 | Secure-code review discipline: never trust client-supplied authority fields; explicit capability-vs-claim separation | — |
| `e2e-testing-patterns` | Testing / QA | §16 | Test-type taxonomy (unit / widget / rules-integration / golden / manual device) and precondition design | Tests are proposed only; none written |
| `architecture-decision-records` | Architecture / docs | §13, §14, §19 | ADR framing: context → options → consequences → decision owner, keeping recommendation separate from decision | Read/used as structure, not as a mandated format |

### 3.1 Skill gaps (reported, not hidden)

| Missing capability | Impact on this review | Substitute used |
| --- | --- | --- |
| No Firestore Security Rules–specific skill | Rules analysis done from first principles + `firebase` skill | Manual line-level trace of `firestore.rules` |
| No biometrics / privacy-compliance skill | Face-verification assessment limited to repo evidence; no legal opinion offered | `007` + explicit non-claims in §9 |
| No payroll-domain skill | Payroll impact stated as dependency, never as computed outcome | §14 D-03 framed as an owner decision |
| No Dart static-analysis skill | No automated dead-code confirmation | Manual reader trace (§6) |

---

## 4. Repository baseline and Git state

### 4.1 Baseline captured before writing this document

| Item | Value |
| --- | --- |
| Branch | `ios-pwa` |
| HEAD | `59fbea70ff4b1df6d79b895a858265ab4fed5c12` |
| Modified (unstaged) | 41 |
| Deleted (staged) | 1 (`kotlin` salive entry) |
| Modified (staged + unstaged) | 2 (`lib/l10n/app_ar.arb`, `lib/l10n/app_en.arb`) |
| Untracked groups | 9 |
| `git diff --check` | exit code 0; only LF→CRLF normalization notices |

### 4.2 Pre-existing untracked artifacts (not created by this review)

`anti-spoofing-phase-0-security-audit.md`, `anti-spoofing-phase-1-implementation-plan.md`, `anti-spoofing-wp-01-execution-report.md`, `b4.txt`, `lib/features/attendance/location/`, `lib/features/leave/`, `lib/features/overtime/`, `test/attendance/location_trust_test.dart`, `test/attendance/mock_location_guard_test.dart`.

### 4.3 Non-authoritative legacy artifacts

These exist in the tree but **must not** be treated as specification:

- `firestore.rules.backup-20261021`
- `firestore.rules.draft`
- `ATTENDANCE_IMPLEMENTATION_GUIDE.md` — contains the phrase “Face verified flag” and predates the current semantics.

Only `firestore.rules`, `lib/`, `test/`, and the three anti-spoofing documents are treated as authoritative.

---

## 5. Writer inventory — `checkInVerified` and `checkOutVerified`

### 5.1 Production writers

| # | Writer | Line | Value written | Condition | Evidence basis | Label |
| --- | --- | --- | --- | --- | --- | --- |
| W-01 | `attendance_service.dart` — online check-in | `:377` | `checkInVerified: true` | Every successful online check-in | **None.** `_requirePhoto = false` at `:43`, so the photo/face block at `:332–353` never executes | **[CONFIRMED]** |
| W-02 | `attendance_service.dart` — online check-out payload | `:209` | `'checkOutVerified': true` | Every online check-out | **None.** `_requirePhoto = false`; the checkout photo block at `:446–457` never executes | **[CONFIRMED]** |
| W-03 | `attendance_service.dart` — online check-out record | `:472` | `checkOutVerified: true` | Same call as W-02 | Same as W-02 | **[CONFIRMED]** |
| W-04 | `attendance_tx_store.dart` — offline check-in | `:102` | `'checkInVerified': false` | Every offline check-in sync | Honest: no face check offline | **[CONFIRMED]** |
| W-05 | `attendance_tx_store.dart` — offline check-out | `:123` | `'checkOutVerified': false` | Every offline check-out sync | Honest | **[CONFIRMED]** |
| W-06 | `attendance_review_apply.dart` — approval payloads | `:195`, `:210` | Inherits W-04/W-05 → `false` | Admin approves a review request | Reuses offline field maps verbatim | **[CONFIRMED]** |
| W-07 | `AttendanceRecord.copyWith` | `:150–151` | Caller-supplied | Any caller | Not a policy enforcement point; `checkOutVerified: true` is passed at `attendance_service.dart:472` | **[CONFIRMED]** |

### 5.2 The decisive asymmetry

> Online writes claim **true** with no face check. Offline and review-apply write **false** with no face check.

Both are *honest about the absence of evidence* only in the offline path. The online path is the outlier: it asserts a verification that did not occur.

### 5.3 Test doubles and tests that encode the current behavior

| File | Line | What it asserts | Consequence for WP-02 |
| --- | --- | --- | --- |
| `test/attendance/clock_integrity_test.dart` | `:73` | `map['checkInVerified'] isTrue` | Will fail when W-01 is corrected |
| `test/attendance/clock_integrity_test.dart` | `:144` | `map['checkOutVerified'] isTrue` | Will fail when W-02 is corrected |
| `test/attendance/attendance_logic_test.dart` | `:93` | `record.checkInVerified isTrue` | Will fail when W-01 is corrected |
| `test/attendance/fake_attendance_service.dart` | `:170`, `:192` | Fake returns `true` for both | Test double mirrors the production falsehood |
| `test/attendance/offline/offline_sync_test.dart` | `:939`, `:951`, `:988` | Offline fields are `false` | Correct today; should remain |
| `test/attendance/offline/attendance_review_apply_test.dart` | `:132–133`, `:201` | Approval fields are `false` | Correct today; should remain |

**[CONFIRMED]** WP-02 will require edits to at least four existing test expectations. This review does **not** write or modify them.

### 5.4 No other production writer exists

Repo-wide search for both identifiers returns only: the model, the two services, the offline store, the state getters, tests, docs, and Rules. **[CONFIRMED]** There is no Cloud Function, no admin web writer, and no migration script that writes these fields. `functions/` and `cloudfunctions/` do not exist; `firebase.json` has no `functions` block. **[CONFIRMED]**

---

## 6. Reader and consumer inventory

| # | Reader | Line | What it does | User-visible? | Label |
| --- | --- | --- | --- | --- | --- |
| R-01 | `AttendanceRecord.fromFirestore` | `:74–75` | `as bool? ?? false` — missing key silently becomes `false` | No | **[CONFIRMED]** |
| R-02 | `AttendanceRecord.toFirestore` | `:103–104` | Emits the booleans | No | **[CONFIRMED]** |
| R-03 | `AttendanceRecord.copyWith` | `:150–151` | Propagates | No | **[CONFIRMED]** |
| R-04 | `AttendanceRecord` equality | `:176–177` | Includes both booleans | No | **[CONFIRMED]** |
| R-05 | `attendance_state.dart` | `:213–217` | `checkInVerified` / `checkOutVerified` getters, documented as “face verification passed” | **No consumer found** | **[CONFIRMED]** |
| R-06 | `attendance_tab.dart` | `:314` | `StatusBadge.verified(...)` — this is the **site/record success** badge, not a face-verification badge | Misleading only if misread; it does not read the booleans | **[CONFIRMED]** |
| R-07 | `report_builder.dart` | `:56–91` | Counts `status == 'present'/'late'`, duration, duplicates, impossible travel | No verification dimension | **[CONFIRMED]** |
| R-08 | `attendance_state.dart` | `:213–217` | Unused getters (dead read path) | No | **[CONFIRMED]** |
| R-09 | `AttendanceReviewRequest` | `:39–60` | Evidence schema contains **no** verification field | No | **[CONFIRMED]** |
| R-10 | `attendance_review_view.dart` | `:313–318`, `:419` | Shows `photoUrl` presence as “Attached” | Indirect | **[CONFIRMED]** |
| R-11 | `firestore.rules` | `:274`, `:360`, `:509–511`, `:572` | Type-check or force-`false` | N/A | **[CONFIRMED]** |

### 6.1 Consequence

> **Nothing in the product currently reads these booleans.** They are written, round-tripped, and never displayed, counted, or used for any decision.

This matters for two reasons:

1. The false claim is currently **latent**, not user-visible — which lowers short-term harm but means no UI presently contradicts the data.
2. Correcting the writers has **no UI regression risk** today, but also **no visible benefit** until reporting/admin surfaces consume the corrected meaning.

**[CONFIRMED]** There is no payroll, export, or report path in the repository that branches on either boolean.

---

## 7. Evidence field inventory beyond the booleans

### 7.1 Fields that exist in the attendance document

| Field | Type | Written by | What it actually proves | Label |
| --- | --- | --- | --- | --- |
| `checkInLocation` / `checkOutLocation` | `GeoPoint` | Client | A coordinate the device claimed at punch time. Not server-validated against a geofence. | **[CONFIRMED]** |
| `checkInPhotoUrl` / `checkOutPhotoUrl` | `String?` | Client | A Storage URL, or `null`. Null in the current GPS-only mode because `_requirePhoto = false`. A URL is **evidence that a file exists**, not proof a face was checked. | **[CONFIRMED]** |
| `distanceFromOffice` | `double?` | Client | Client-computed distance from the matched site at check-in. Rules do not require or verify it. | **[CONFIRMED]** |
| `checkInSiteId` / `checkInSiteName` | `String?` | Client | Historical snapshot of the site the client selected. | **[CONFIRMED]** |
| `checkOutSiteId` / `checkOutSiteName` | `String?` | Client | Same at check-out. | **[CONFIRMED]** |
| `checkInTime` / `checkOutTime` | `Timestamp` | Server (`request.time`) | **Trusted** clock. Rules enforce skew and ordering. | **[CONFIRMED]** |
| `createdAt` | `Timestamp` | Server | Trusted receipt time. | **[CONFIRMED]** |
| `date` | `Timestamp` | Client claim, server-pinned to the day of `request.time` | Trusted day bucket. | **[CONFIRMED]** |
| `status` | `String` | Client (`present`/`late`) | A label, not a verification. | **[CONFIRMED]** |
| `origin` | `String` | Client (`offline`) | Provenance marker, not assurance. | **[CONFIRMED]** |
| `deviceCheckInEventId` / `deviceCheckOutEventId` / `deviceEventTime` | `String`/`Timestamp` | Client | Idempotency and offline window markers. | **[CONFIRMED]** |

### 7.2 Accuracy: present in the client, absent from the record

**[CONFIRMED]** `accuracyMeters` is used only as a *transient* input to site resolution (`site_service.dart:34`, `:272`, `:297–298`; `attendance_service.dart:96–134`). It decides whether the fix is *confidently inside*, *indeterminate*, or *confidently outside* a radius.

**[CONFIRMED]** No `checkInAccuracy` or `checkOutAccuracy` field exists anywhere. Accuracy is **never persisted**, never in Rules, and never available to an auditor after the fact. The Phase 1 §11.1 `checkInEvidence` map is the proposed home for it; it does not exist yet.

### 7.3 Fields that do **not** exist (WP-02 gap)

| Proposed field (Phase 1 §11.1) | Exists today? | Consequence |
| --- | --- | --- |
| `checkInPresenceVerified` / `checkOutPresenceVerified` | **No** | No server-owned presence statement |
| `checkInVerificationMethod` / `checkOutVerificationMethod` | **No** | Cannot distinguish face vs QR+GPS vs legacy |
| `presenceStatus` | **No** | No `pending`/`accepted`/`needs_review`/`rejected` lifecycle on the record |
| `payrollEligible` | **No** | Payroll must infer eligibility from raw booleans |
| `serverEvaluatedAt` / `policyVersion` | **No** | No record of which policy accepted the row |
| `checkInDistanceMeters` / `checkOutDistanceMeters` | **No** | No authoritative distance |
| `clientClaimedDistanceMeters` | **No** | No fraud-analytics separation |
| `checkInEvidence` / `checkOutEvidence` | **No** | Accuracy, mock flag, provider, QR id, device id, attestation all unrecorded |
| `checkInDeviceId` / `checkOutDeviceId` | **No** | No device binding on the record |
| `clientEventId` | **No** (offline uses `deviceCheckInEventId`) | Naming/echo mismatch |

### 7.4 Offline and review evidence

| Artifact | Verification-relevant content | Gap | Label |
| --- | --- | --- | --- |
| `offline_event.dart` | Local status, reason, attempts, admin decision, photo URL, coordinates | Local-only; tamperable at rest | **[CONFIRMED]** |
| `attendance_review_request.dart` | 16 frozen evidence fields incl. `photoUrl`, `siteRadiusMeters`, `reviewReason`, `attempts` | No evidence level, no mock flag, no accuracy, no device id | **[CONFIRMED]** |
| `attendance_review_apply.dart` | Reuses offline maps; adds `checkInApprovedBy`/`checkOutApprovedBy` | Approval is a *workflow* decision, not a *verification* | **[CONFIRMED]** |
| `report_builder.dart` | Impossible-travel detector, duplicate-day quarantine | Detective only; no verification dimension | **[CONFIRMED]** |

### 7.5 Structural observation

The system has **structured provenance** (offline markers, review requests, approval audit keys) but **no structured assurance**. It can say *where a row came from*; it cannot say *what was verified*.

---

## 8. Firestore Rules analysis

### 8.1 Branch-by-branch

| Branch | Function | Verification constraint on `checkInVerified` | On `checkOutVerified` | Key allowlist | Derived by server? |
| --- | --- | --- | --- | --- | --- |
| Online create | `attendanceCreateOk()` `:265–277` | `is bool` only (`:274`) | **None** | **No `hasOnly`** | **No** |
| Online update | `attendanceUpdateOk()` `:283–296` | N/A (immutable) | Allowed in changed set (`:287–289`), **any boolean** | Yes, changed-keys | **No** |
| Offline create | `attendanceOfflineCreateOk()` `:351–368` | `is bool` only (`:360`) | **None** | **No `hasOnly`** | **No** |
| Offline update | `attendanceOfflineUpdateOk()` `:376–402` | N/A | Allowed in changed set (`:382–385`), **any boolean** | Yes, changed-keys | **No** |
| Review-apply create | `reviewApplyCreateOk()` `:498–522` | `== false` (`:510`) | `== false` (`:511`) | Yes | **No** (mirrors frozen request) |
| Review-apply update | `reviewApplyUpdateOk()` `:559–580` | N/A | `== false` (`:572`) | Yes | **No** (mirrors frozen request) |

### 8.2 Confirmed Rules findings

| ID | Finding | Evidence | Severity | Label |
| --- | --- | --- | --- | --- |
| R-01 | Online create has **no** `hasOnly` allowlist; a client may add arbitrary extra fields | `:265–277`; no `hasOnly` anywhere in the function | HIGH | **[CONFIRMED]** |
| R-02 | Online create only type-checks `checkInVerified`; it may be `true` with no verification | `:274` | HIGH | **[CONFIRMED]** |
| R-03 | Online create does **not** constrain `checkOutVerified` at all; a record with `checkOutTime: null` may still claim `checkOutVerified: true` | `:272` requires null checkout time; no constraint on the boolean | HIGH | **[CONFIRMED]** |
| R-04 | Online update accepts any boolean for `checkOutVerified` | `:287–289` (key allowlist only) | HIGH | **[CONFIRMED]** |
| R-05 | Offline create only type-checks `checkInVerified`; it may be `true` | `:360` | HIGH | **[CONFIRMED]** |
| R-06 | Offline update accepts any boolean for `checkOutVerified` | `:382–385` | HIGH | **[CONFIRMED]** |
| R-07 | Only the review-apply branches force `false` | `:510–511`, `:572` | — | **[CONFIRMED]** |
| R-08 | Rules never derive verification truth; they are shape validators | Entire `attendance` block `:240–580` | CRITICAL (structural) | **[CONFIRMED]** |
| R-09 | Online create does not require a location at all | `:265–277` — no `checkInLocation` check | HIGH | **[CONFIRMED]** |
| R-10 | `distanceFromOffice` is unconstrained and unverifiable | No mention in `attendanceCreateOk()` | MEDIUM | **[CONFIRMED]** |
| R-11 | Rules cannot compute Haversine, so authoritative distance cannot live in Rules | Rules language limitation; Phase 1 §21.2 | BLOCKER | **[CONFIRMED]** |
| R-12 | No backend exists to derive or sign verification truth | No `functions/`; `firebase.json` has no `functions` block | **BLOCKED** | **[CONFIRMED]** |

### 8.3 The one-sentence Rules verdict

> **The Rules validate that a client *said* something in the right shape; they never validate that the *claim is true*.**

### 8.4 Important correction to a common assumption

A working assumption sometimes stated is that “offline and review branches both require `false`.” **That is not accurate.**

- Review-apply branches require `false` **[CONFIRMED]** (`:510–511`, `:572`).
- The **offline create** branch only requires `is bool` **[CONFIRMED]** (`:360`).
- The **offline update** branch allows any boolean **[CONFIRMED]** (`:382–385`).

Therefore an offline-shaped write can also carry a forged `true`. Only the admin review-apply path is value-constrained.

---

## 9. Face-verification capability assessment (repo evidence only)

### 9.1 What the repository contains

| Component | Evidence | Status |
| --- | --- | --- |
| Face gate flag | `attendance_service.dart:40–45` — `_requirePhoto = false`, `requirePhoto` getter | Present but **OFF** |
| Photo capture + upload | `:332–353`, `:446–457` | Present but **unreachable** while the flag is false |
| Mock face API | `mock_azure_face_api.dart`, used at `:345–347` in testing mode | Test-only |
| Real face call stub | `_detectFacesReal()` at `:620–628` | Present; **no success path exercised in production** |
| Face-count check | `:350–352` — throws if `faceIds.isEmpty` | Detection, not identity match |
| Storage upload | `_uploadPhoto` | Present; writes a URL |
| Liveness / presentation-attack detection | **Absent** | Not found anywhere |
| Server-side face check | **Absent** | No backend |
| Biometric template storage | **Absent** | No template, embedding, or gallery |
| Identity match against enrolled employee | **Absent** | No enrollment model |

### 9.2 What can be concluded

1. **[CONFIRMED]** The repository contains a **face-detection call path**, not a face-*verification* system. Detection answers “is a face present in this image,” not “is this the enrolled employee.”
2. **[CONFIRMED]** The gate is disabled (`_requirePhoto = false`), so **no face code runs** on any production punch.
3. **[CONFIRMED]** Even if the gate were enabled, the outcome would be a **boolean presence-of-face check**, not identity verification, and it would still be client-side and unauthenticated by the server.
4. **[UNKNOWN]** Whether the external Azure Face resource is configured, credentialed, licensed, or still active. No credentials are in the repo, and none were tested.
5. **[BLOCKED]** Any claim of genuine face *verification* requires enrollment, liveness, server-side comparison, and an audit record — none exist.

### 9.3 Explicit non-claims

This review does **not** claim:

- that biometric capability exists, works, or is legally permissible;
- that any employee’s face data was processed;
- that reviving the gate would be secure;
- that a photo URL constitutes identity evidence.

**Conclusion:** The current `*Verified` booleans cannot be interpreted as face verification, because no face verification is performed and none is implemented.

---

## 10. Semantic gap analysis

| # | The schema/UI claims | What actually happens | Gap | Consequence | Label |
| --- | --- | --- | --- | --- | --- |
| G-01 | `checkInVerified` = “Face verification passed” (`attendance_record.dart:25`) | Hardcoded `true` (`attendance_service.dart:377`) | Claim without evidence | False audit record | **[CONFIRMED]** |
| G-02 | `checkOutVerified` = “Face verification passed” (`:26`) | Hardcoded `true` (`:209`, `:472`) | Claim without evidence | False audit record | **[CONFIRMED]** |
| G-03 | `attendance_state.dart:213` documents the getter as face verification | No consumer | Latent misleading API | Future UI could display a false claim | **[CONFIRMED]** |
| G-04 | Offline path is “honest” | Writes `false` | Correct, but indistinguishable from “face check failed” | No way to tell “not attempted” from “attempted and failed” | **[CONFIRMED]** |
| G-05 | Reports summarize attendance | Ignore verification entirely | No verification dimension | Payroll cannot distinguish legacy/GPS/face | **[CONFIRMED]** |
| G-06 | Review requests carry evidence | No evidence-level field | Admin cannot see what was verified | Approval is workflow, not assurance | **[CONFIRMED]** |
| G-07 | Historical rows are trustworthy | All successful online rows are `true` | Contaminated history | Cannot be repaired without rewriting audit data | **[CONFIRMED]** |
| G-08 | Record shape is controlled | Online/offline create have no key allowlist | Arbitrary fields and forged booleans | Rules cannot be relied on as a schema gate | **[CONFIRMED]** |

### 10.1 The core semantic defect

> **Three different states are collapsed into one boolean:**
> 1. “a face check ran and passed,”
> 2. “a face check ran and failed,”
> 3. “no face check was attempted.”
>
> Today, state 1 is written without ever occurring, and states 2 and 3 are both written as `false`.

WP-02 must separate **what was verified** from **whether the row is acceptable**, or the ambiguity simply moves.

---

## 11. Findings register

| ID | Finding | Severity | Evidence | Label |
| --- | --- | --- | --- | --- |
| F-WP02-01 | Online check-in asserts `checkInVerified: true` with no face check | CRITICAL | `attendance_service.dart:43`, `:377` | **[CONFIRMED]** |
| F-WP02-02 | Online check-out asserts `checkOutVerified: true` with no face check | CRITICAL | `attendance_service.dart:209`, `:472` | **[CONFIRMED]** |
| F-WP02-03 | Offline writes honest `false`, creating inconsistent semantics across paths | HIGH | `attendance_tx_store.dart:102–103`, `:123` | **[CONFIRMED]** |
| F-WP02-04 | Offline cannot distinguish “not attempted” from “failed” | MEDIUM | Same boolean, no method/status field | **[CONFIRMED]** |
| F-WP02-05 | Rules only type-check the booleans on create and allow any boolean on update | CRITICAL | `firestore.rules:274`, `:287–289`, `:360`, `:382–385` | **[CONFIRMED]** |
| F-WP02-06 | Online create has no key allowlist; arbitrary fields accepted | HIGH | `firestore.rules:265–277` | **[CONFIRMED]** |
| F-WP02-07 | `checkOutVerified: true` is accepted on a record with no check-out | HIGH | `firestore.rules:272` + absent boolean constraint | **[CONFIRMED]** |
| F-WP02-08 | Rules do not require a location for online check-in | HIGH | `attendanceCreateOk()` has no `checkInLocation` | **[CONFIRMED]** |
| F-WP02-09 | Accuracy is never persisted, so fix quality is unauditable | MEDIUM | `site_service.dart:34`; no field in model | **[CONFIRMED]** |
| F-WP02-10 | No verification dimension in reports or exports | HIGH | `report_builder.dart:56–91` | **[CONFIRMED]** |
| F-WP02-11 | No evidence level in review requests; approval cannot express assurance | MEDIUM | `attendance_review_request.dart:39–60` | **[CONFIRMED]** |
| F-WP02-12 | No consumer reads the booleans, so the falsehood is latent but uncorrected | MEDIUM | §6 | **[CONFIRMED]** |
| F-WP02-13 | Face gate disabled; face capability is detection-only and unverified | HIGH | `attendance_service.dart:43`, `:345–352`, `:620–628` | **[CONFIRMED]** |
| F-WP02-14 | Historical online rows are contaminated and must not be rewritten | HIGH | Phase 1 §11.2; all online writes `true` | **[CONFIRMED]** |
| F-WP02-15 | Existing tests assert the false behavior | MEDIUM | `clock_integrity_test.dart:73`, `:144`; `attendance_logic_test.dart:93` | **[CONFIRMED]** |
| F-WP02-16 | No backend exists to own verification truth | **BLOCKED** | No `functions/`; no `firebase.json` functions block | **[CONFIRMED]** |
| D-WP02-01 | Whether `*Verified` means face-only, presence, or splits into dimensions | — | §12–§14 | **[OWNER DECISION]** |

---

## 12. Evidence-model options

Three viable models. Each is stated as a **design option**, not a recommendation until §13.

### 12.1 Option A — Face-only, strict

**Definition.** `checkInVerified` / `checkOutVerified` keep their documented meaning: *a real face check passed.* Every non-face path writes `false`. No new presence field on the record; presence remains implicit in `status` + location.

| Dimension | Assessment |
| --- | --- |
| Semantic honesty | Highest — the field means exactly what it says |
| Data migration | None required; historical `true` rows remain wrong but are not rewritten |
| Rules change | Minimal: force `false` on client writes; add `hasOnly` |
| Backend dependency | Low for correctness; face revival would need a backend later |
| Reporting | Must add a `legacy_unverified` interpretation for historical `true` rows |
| Payroll risk | High ambiguity: `false` covers “GPS-only,” “face failed,” and “offline” |
| Employee UX | No change (no UI consumes it) |
| Auditability | Medium — honest but coarse; cannot say *what* was verified |
| Reversibility | High — field meaning is stable |
| Effort | **S** |

**Fatal weakness:** `false` becomes a catch-all. It fixes the lie but does not create evidence.

### 12.2 Option B — Presence verification

**Definition.** Repurpose the booleans to mean *“presence evidence was sufficient”* rather than *“a face matched.”* GPS+site+time becomes a legitimate `true` once a server evaluates it.

| Dimension | Assessment |
| --- | --- |
| Semantic honesty | Medium — honest only if the field is renamed and re-documented |
| Data migration | **Dangerous**: historical `true` would silently change meaning from “face” to “presence” |
| Rules change | Same allowlist work as A |
| Backend dependency | **High** — presence must be server-evaluated or the repurposing repeats the same lie |
| Reporting | Simplest totals, but conflates assurance levels |
| Payroll risk | High — a silent semantic redefinition can retroactively legitimize weak rows |
| Employee UX | Low |
| Auditability | Low — one boolean still cannot express method |
| Reversibility | **Low** — once history is reinterpreted, it cannot be un-interpreted |
| Effort | **M** |

**Fatal weakness:** it repairs the lie by moving the goalposts, and it rewrites the meaning of existing data without rewriting the data.

### 12.3 Option C — Separate dimensions (recommended candidate)

**Definition.** Keep the face booleans strictly face-only (Option A semantics), **and** add server-owned presence fields per Phase 1 §11.1: `*PresenceVerified`, `*VerificationMethod`, `presenceStatus`, `payrollEligible`, `*Evidence`, `*DistanceMeters`, `*DeviceId`, `policyVersion`, `serverEvaluatedAt`.

| Dimension | Assessment |
| --- | --- |
| Semantic honesty | Highest — face and presence are distinct, each with its own field |
| Data migration | Additive only; historical rows read as `legacy_unverified` |
| Rules change | Add `hasOnly`; exclude presence fields from client writes |
| Backend dependency | **High** — the new fields are only trustworthy when server-written (WP-03) |
| Reporting | Can show totals unchanged + a verification dimension |
| Payroll risk | Lowest — explicit `payrollEligible`, no reinterpretation |
| Employee UX | Neutral; optional badge later |
| Auditability | Highest — method, evidence, distance, device, policy all recorded |
| Reversibility | High — additive fields can be ignored |
| Effort | **M–L** (schema + reporting + admin consumers) |

**Weakness:** without WP-03 it adds fields whose values are still client-written — which would recreate the same trust problem under new names. It must be sequenced with a server-writer or explicitly ship the fields as `null`/`legacy` until the server exists.

### 12.4 Comparison matrix

| Criterion | A — Face-only | B — Presence | C — Separate dimensions |
| --- | --- | --- | --- |
| Honesty about current data | High | Low | High |
| Migration risk | Low | **High** | Low |
| Backend required for correctness | No | **Yes** | Partial (fields trustworthy only with server) |
| Expresses *method* | No | No | **Yes** |
| Payroll clarity | Medium | Low | **High** |
| Audit completeness | Medium | Low | **High** |
| Implementation effort | **S** | M | M–L |
| Reversibility | High | Low | High |
| Fixes AC-16 | Yes | Yes (by redefinition) | Yes |
| Fixes AC-10 | Partially | No | **Yes** (with WP-03) |
| Fixes AC-15 | Yes | Risky | **Yes** |

### 12.5 What each option requires from WP-03

| Option | WP-03 obligation |
| --- | --- |
| A | None for correctness; optional later face revival |
| B | Server must compute and write presence, or `true` remains a client claim |
| C | Server must write all presence/method/evidence fields; client must be forbidden |

---

## 13. Recommendation (non-binding)

> **This section is advice. It decides nothing.**

**Recommendation: Option C — separate dimensions.**

Reasons:

1. It is the only option that fixes the false claim **without** redefining historical data.
2. It preserves the documented face meaning (aligns with AC-16 and D-01).
3. It creates room for a future face revival or a formal retirement without another schema break.
4. It gives payroll an explicit `payrollEligible` signal instead of forcing inference from a boolean.
5. It matches the Phase 1 §11.1 data model, so WP-02 and WP-03 stay aligned.

**Conditions that must hold before C is executed:**

- **C-1** `presenceStatus`, `*VerificationMethod`, and `*Evidence` must be **server-written only**. If WP-03 is not ready, they must be absent or `null`, never client-written — otherwise C becomes B with extra steps.
- **C-2** Historical rows must be reported as `legacy_unverified`, never rewritten.
- **C-3** The face booleans must be corrected to `false` on every non-face path **in the same change** that introduces the new fields, or the schema will contain two contradictory claims.
- **C-4** Reporting totals must remain numerically unchanged; the verification dimension is additive.

**What this recommendation does not decide:** whether face verification is revived or retired (D-12), payroll treatment (D-03), historical flagging policy (D-04), or any of D-01…D-12.

---

## 14. Owner decisions D-01 … D-12

All decisions below are **OPEN**. The “Plan default” column reproduces Phase 1 §19 for convenience and **is not an approval**.

### 14.1 Master table

| ID | Decision | WP-02 dependency | Repo evidence | Impact if deferred | Plan default (non-binding) | Status |
| --- | --- | --- | --- | --- | --- | --- |
| **D-01** | Confirm `checkInVerified`/`checkOutVerified` mean **face verification only** | **Blocking** | `attendance_record.dart:25–26` | WP-02 cannot choose a semantics; the lie persists | Yes | **OPEN** |
| **D-02** | QR on native too, or PWA-only | Indirect | No QR implementation exists | WP-04/06 sequencing | PWA-mandatory first | **OPEN** |
| **D-03** | Payroll treatment of `pending_review` events | High | `report_builder.dart` ignores it; payroll external | Payroll may pay unverified time | Exclude until accepted | **OPEN** |
| **D-04** | Flag historical GPS-only rows in payroll exports | **Blocking for reporting** | Historical rows all `true` | False face-verified history persists | Flag, do not rewrite | **OPEN** |
| **D-05** | Behavior when QR display is offline | Indirect | No QR exists | Operational continuity | Fail closed on PWA | **OPEN** |
| **D-06** | Keep or shorten the 7-day offline window | Low | `offline_tx.dart:16` | Fraud window vs UX | Keep 7 days | **OPEN** |
| **D-07** | Audit log retention and PII scope | Medium | No audit collection exists | Privacy exposure | Minimum necessary | **OPEN** |
| **D-08** | Forced-update policy for old clients | Medium | No version gate in code | Rules lockdown may break clients | Enforce min version | **OPEN** |
| **D-09** | Accept residual risk of on-site QR relay/collusion | High | No software fix exists | Accepted residual risk | Document and monitor | **OPEN** |
| **D-10** | Approve Cloud Functions budget/region/runtime | **Blocking WP-03** | No `functions/` | No server truth possible | Blaze, nearest region | **OPEN** |
| **D-11** | Whether admins may still delete attendance | Medium | Admin rules path exists | Audit vs operations | Server-only soft delete | **OPEN** |
| **D-12** | Face verification: revive or formally retire | **Blocking** | Gate off; detection-only | `*Verified` has no future meaning | Decide before WP-02 ships | **OPEN** |

### 14.2 Decisions WP-02 cannot proceed without

**D-01 — Semantics of the booleans.**
Options: (a) face-only, strict; (b) presence; (c) split dimensions. Everything else in WP-02 is downstream of this. Repo evidence supports (a) or (c); (b) requires reinterpreting history.

**D-12 — Revive or retire face verification.**
If **retire**: the booleans become permanently `false` for new rows and are documented as deprecated; Option A or C works; no biometric program is needed.
If **revive**: a real verification program (enrollment, liveness, server check, consent, retention) is required before any `true` is written; WP-02 must not pre-empt it.
If **undecided**: WP-02 must write `false` everywhere and must not add a face `true` path.

**D-03 — Payroll treatment.**
Determines whether `payrollEligible` is a hard gate or a reporting hint. The repository cannot answer this; payroll is external.

**D-04 — Historical flagging.**
Determines whether reporting treats pre-migration `true` as `legacy_unverified`. Without it, reports will keep implying face verification for years of rows.

### 14.3 Decisions WP-02 depends on indirectly

| ID | Why it reaches WP-02 |
| --- | --- |
| D-02 | Determines whether `VerificationMethod` needs a `qr_plus_gps` value on native |
| D-06 | Bounds how long offline evidence can be stale before it must be `needs_review` |
| D-07 | Sets what evidence may be retained in `*Evidence` maps |
| D-09 | Determines whether collusion is documented as accepted residual risk |
| D-10 | Determines whether new presence fields can ever be server-written |
| D-11 | Determines whether applied/approved rows can later be deleted |

### 14.4 Sub-decisions this review surfaces that Phase 1 did not enumerate

These are **additional** owner-facing questions, all **OPEN**:

| ID | Question | Why it matters | Evidence |
| --- | --- | --- | --- |
| D-01a | Should `false` be split into “not attempted” vs “attempted and failed”? | A single `false` cannot express either | `attendance_tx_store.dart:102`; `attendance_service.dart:377` |
| D-01b | Should the record carry an explicit `verificationMethod` even when unverified (`legacy_unverified`)? | Needed for reporting and audit | No such field exists |
| D-01c | Should the UI disclose verification level to employees/admins? | Avoids implying verification that did not happen | `attendance_tab.dart:314` badge is unrelated |
| D-01d | Should `checkOutVerified: true` be forbidden when `checkOutTime` is null? | Currently accepted | `firestore.rules:272` |
| D-01e | Should online create gain a `hasOnly` allowlist **before** WP-03? | Closes forged-field and forged-boolean writes | `firestore.rules:265–277` |

---

## 15. Attack scenario analysis

Ten scenarios, each with precondition, existing defense, missing defense, detectable evidence, mitigation, and owning WP.

### 15.1 Summary table

| ID | Attack | Precondition | Existing defense | Missing defense | Detectable evidence | Mitigation | Owning WP |
| --- | --- | --- | --- | --- | --- | --- | --- |
| AS-01 | GPS-only punch recorded as face-verified | Any successful online punch | None | No face check; hardcoded `true` | `checkInVerified: true` with `checkInPhotoUrl: null` | Write `false`; add method field | **WP-02** |
| AS-02 | Direct SDK create with forged `checkInVerified: true` | Valid account + bound device | Auth only | Create has no value check, no allowlist | Field set without any photo/evidence | Force `false`; add `hasOnly` | **WP-02** |
| AS-03 | Direct SDK update with forged `checkOutVerified: true` | Own daily record, no checkout yet | Key allowlist only | No value constraint | Checkout flag true with no checkout evidence | Constrain value / server-only | **WP-02** |
| AS-04 | Fake GPS produces an in-radius fix | Mock-location capability | Android mock guard (WP-01, not device-verified); iOS signal-only; PWA none | No server geofence; no attestation binding | Mock flag not persisted; no `*Evidence` | Persist mock/provider; server geofence | **WP-03** (evidence in WP-02) |
| AS-05 | Photo substitution (gallery/replay) counted as face evidence | Face gate enabled | Face-count check only | No liveness, no freshness, no server match | Static identical photo; no capture timestamp | Liveness + server match | **Out of scope / WP-08** |
| AS-06 | Presentation attack (photo-of-photo / screen) | Face gate enabled | None | No anti-spoofing | Not detectable client-side | Liveness / depth | **Out of scope** |
| AS-07 | Local offline DB tampering before sync | Physical/rooted device | SQLite local only | No signature/MAC over evidence | Field changes vs queue history | Sign evidence; server re-evaluate | **WP-03** |
| AS-08 | Duplicate/replayed offline event double-counts a day | Ability to re-queue an event | Idempotency decider; Rules first-transition-only | No cross-day replay detection for distinct IDs | Duplicate day quarantined in reports (detective) | Keep idempotency; report duplicates | **WP-07 / existing** |
| AS-09 | Clock/date manipulation shifts a punch | Writable OS clock | Server timestamps; ±skew; day-pinning | Offline window ±7 days still admits backdating | `deviceEventTime` vs `createdAt` gap | Keep windows; review large gaps | **Existing / WP-07** |
| AS-10 | On-site QR relay / buddy punching | Colleague present at site | None | No binding of QR to person | Same device/site patterns; impossible-travel may miss | Accept residual risk; monitor | **WP-04 / D-09** |

### 15.2 Detail on the four scenarios WP-02 must answer

**AS-01 — GPS-only recorded as face-verified.**

- *Precondition:* any employee checks in online.
- *Existing defense:* none.
- *Missing defense:* the writer never asks whether a face check ran.
- *Detectable evidence:* `checkInVerified == true` alongside `checkInPhotoUrl == null` and `_requirePhoto == false`.
- *Mitigation:* write `false` unless a recorded face method exists; add `checkInVerificationMethod`.
- *Owning WP:* **WP-02**.

**AS-02 — Forged boolean on create.**

- *Precondition:* authenticated, bound device; a crafted client bypassing the app.
- *Existing defense:* authentication, ownership, day bucket, clock window.
- *Missing defense:* no `hasOnly`, no value constraint on either boolean.
- *Detectable evidence:* a create whose verification field is `true` while no photo/evidence fields exist; extra unknown keys.
- *Mitigation:* add `hasOnly`; require `checkInVerified == false` (and `checkOutVerified == false`) on client creates; move truth to server.
- *Owning WP:* **WP-02** (client-write constraints), **WP-03** (server truth).

**AS-03 — Forged checkout boolean on update.**

- *Precondition:* own record with a check-in and no check-out.
- *Existing defense:* changed-key allowlist; time ordering.
- *Missing defense:* any boolean accepted.
- *Detectable evidence:* `checkOutVerified: true` with a null/absent photo and no review approval.
- *Mitigation:* constrain to `false` on client updates; server-only thereafter.
- *Owning WP:* **WP-02**.

**AS-04 — Fake GPS produces an in-radius fix.**

- *Precondition:* mock-location capability on the device.
- *Existing defense:* WP-01 Android mock guard (implemented, **not device-verified**); iOS positive-signal only; Web/PWA has no signal.
- *Missing defense:* no server geofence; no persisted mock flag; no attestation binding.
- *Detectable evidence:* currently **none persisted** — the mock verdict is not written to the record.
- *Mitigation:* persist mock/provider/accuracy in `*Evidence` (WP-02), enforce server distance (WP-03).
- *Owning WP:* **WP-03** (with WP-02 evidence fields as prerequisite).

---

## 16. Proposed test matrix

> **Proposed only. No test is written by this review.**

| # | Scenario | Type | Preconditions | Expected outcome | Expected evidence status |
| --- | --- | --- | --- | --- | --- |
| T-01 | Online check-in with `_requirePhoto = false` writes `checkInVerified: false` | Unit | Fake Firestore; valid site; no photo | Map contains `false` | `unverified` / `legacy_unverified` |
| T-02 | Online check-out writes `checkOutVerified: false` | Unit | Existing record; no photo | `checkOutWriteMap` has `false` | `unverified` |
| T-03 | Offline check-in writes `false` | Unit | Pending check-in event | `checkInFields['checkInVerified'] == false` | `offline_captured` |
| T-04 | Offline check-out writes `false` | Unit | Pending check-out event | `checkOutFields['checkOutVerified'] == false` | `offline_captured` |
| T-05 | Review-apply check-in writes `false` + audit keys | Unit | Approved request | Fields `false`; `checkInApprovedBy` set | `manual_admin` |
| T-06 | Review-apply check-out writes `false` + audit keys | Unit | Approved request | Fields `false`; `checkOutApprovedBy` set | `manual_admin` |
| T-07 | Rules reject client-set `checkInVerified: true` on create | Rules integration | Emulator; authenticated owner | `permission-denied` | `rejected` |
| T-08 | Rules reject client-set `checkOutVerified: true` on update | Rules integration | Emulator; existing record | `permission-denied` | `rejected` |
| T-09 | Rules reject unknown extra keys on create | Rules integration | Emulator; crafted payload | `permission-denied` | `rejected` |
| T-10 | Model round-trip preserves booleans; missing keys default `false` | Unit | Firestore map without keys | `false` defaults; equality holds | `unverified` |
| T-11 | Legacy row with `true` reported as `legacy_unverified` | Unit / golden | Fixture row `true`, no method | Report labels it legacy; totals unchanged | `legacy_unverified` |
| T-12 | Verification dimension does not change existing totals | Unit / snapshot | Mixed fixture set | `present`/`late`/hours identical to baseline | `mixed` |
| T-13 | Admin/report UI never claims face verification for unverified rows | Widget | Row with `false` / missing | No “verified” face claim rendered | `unverified` |
| T-14 | Offline sync preserves evidence status through `pending_review` | Integration | Queued needs-review event | Status remains reviewable; no auto-accept | `pending_review` |
| T-15 | Historical rows are untouched by the migration | Data audit | Pre-migration export | Byte-identical values for old rows | `legacy_unverified` |

### 16.1 Test-type coverage rationale

- **Unit** (T-01…T-06, T-10…T-12): pure map/model logic, fastest and most deterministic.
- **Rules integration** (T-07…T-09): only an emulator can prove the Rules actually reject forged values; unit tests cannot.
- **Widget** (T-13): proves the UI does not over-claim.
- **Integration** (T-14): proves the offline path does not auto-accept.
- **Data audit** (T-15): proves no historical rewrite.

### 16.2 Known current tests that must change

`clock_integrity_test.dart:73`, `:144`; `attendance_logic_test.dart:93`; `fake_attendance_service.dart:170`, `:192`. These currently assert `true` and will fail under any correct WP-02. This review does not modify them.

---

## 17. Impact and blast radius

| Area | Impact | Can WP-02 do it without WP-03? |
| --- | --- | --- |
| `attendance_record.dart` | Add/normalize semantics; possible new fields | **Yes** (additive) |
| `attendance_service.dart` | Change four `true` writes to `false` | **Yes** |
| `attendance_tx_store.dart` | Already correct; may add method/status | **Yes** |
| `attendance_review_request.dart` | Add evidence-level field (optional) | **Yes**, but Rules contract change required |
| `firestore.rules` | Add `hasOnly`; constrain booleans to `false` | **Yes** |
| `report_builder.dart` | Add verification dimension without changing totals | **Yes** |
| Admin/review UI | Avoid implying verification | **Yes** |
| Presence fields (`*PresenceVerified`, `*Evidence`, …) | Server-owned values | **No** — must remain absent/`null` until WP-03 |
| Payroll exports | `payrollEligible` semantics | **No** — depends on D-03 and server truth |
| Historical data | Must remain untouched | **Yes** (policy), requires D-04 |

### 17.1 Blast radius warning

Changing `checkInVerified`/`checkOutVerified` to `false` is a **data-semantics change with no current UI consumer**. That makes it low-risk to ship and easy to under-test. The risk is not breakage; it is **silent acceptance of a new lie** if the new fields are also client-written.

---

## 18. Acceptance criteria mapping

| AC | Requirement | Current status | What WP-02 must prove |
| --- | --- | --- | --- |
| **AC-10** | Client booleans cannot determine approval | **[NOT SATISFIED]** | Server (WP-03) ignores client verification claims; WP-02 must at minimum stop writing `true` and forbid client `true` |
| **AC-15** | Historical records and reporting remain compatible | **[NOT SATISFIED]** | Old rows read unchanged; new reporting dimension is additive |
| **AC-16** | `*Verified` mean face verification only | **[NOT SATISFIED]** — violated at `attendance_service.dart:209`, `:377`, `:472` | Every non-face path writes `false`; face path writes `true` only after a real check |

### 18.1 WP-02 readiness verdict

| Prerequisite | State |
| --- | --- |
| Semantics decided | **NO** — D-01 open |
| Face revive/retire decided | **NO** — D-12 open |
| Historical policy decided | **NO** — D-04 open |
| Payroll policy decided | **NO** — D-03 open |
| Rules allowlist approved | **NO** — D-01e open |
| Backend available for new fields | **NO** — D-10 / WP-03 blocked |

**Verdict: WP-02 is NOT ready to implement.** It is ready to be *decided*.

---

## 19. Risks, unknowns, blockers, rollback

### 19.1 Risks

| ID | Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- | --- |
| RK-01 | New presence fields are client-written, recreating the falsehood | Medium | High | Enforce server-only or ship them `null` |
| RK-02 | Historical `true` rows are silently reinterpreted | Medium | High | D-04; report as `legacy_unverified` |
| RK-03 | Payroll pays unverified time during transition | Medium | High | D-03; gate on `payrollEligible` |
| RK-04 | Rules lockdown breaks admin review apply | High | High | Sequence WP-03 `decideAttendanceReview` first |
| RK-05 | Tests asserting `true` are “fixed” by weakening assertions | Medium | Medium | Require behavioral assertions, not snapshot churn |
| RK-06 | Face semantics drift again after WP-02 | Medium | Medium | Add a single source-of-truth doc comment + test |
| RK-07 | Offline rows look “verified” because `false` is ambiguous | High | Medium | Add method/status fields (D-01a) |

### 19.2 Relevant unknowns

| ID | Unknown | Blocking? |
| --- | --- | --- |
| U-01 | Billing plan supports Functions | Yes (WP-03) |
| U-02 | App Check enforcement state | No (WP-02) |
| U-04 | Production clients older than audited commit | Medium |
| U-06 | Payroll consumes Firestore directly or export | Yes (D-03) |
| U-07 | Admins use review UI in production | Medium |
| U-09 | Legal/privacy retention for location evidence | Medium (D-07) |

### 19.3 Blockers

1. **No backend exists.** New presence fields cannot be made trustworthy.
2. **Rules cannot compute distance.** Authoritative geofence must be a Function.
3. **Admin apply is client-side.** Rules hardening must be sequenced with WP-03.
4. **PWA has no mock signal.** Only server + QR can add assurance there.

### 19.4 Rollback (WP-02 scope)

1. Revert the writer changes (`true` → `false`) if payroll or reporting breaks.
2. Stop displaying new verification fields; leave data in place.
3. Keep all rows; do not delete or rewrite.
4. Re-run T-10…T-12 to confirm totals are unchanged.
5. Historical rows are untouched by design, so rollback has no data-migration step.

---

## 20. Git verification, sign-off, and stop

### 20.1 Final verification commands

```
git rev-parse --abbrev-ref HEAD
git rev-parse HEAD
git status --short
git diff --check
```

### 20.2 Final state

| Check | Expected | Result |
| --- | --- | --- |
| Branch unchanged | `ios-pwa` | **PASS** |
| HEAD unchanged | `59fbea70ff4b1df6d79b895a858265ab4fed5c12` | **PASS** |
| Only one new file | `anti-spoofing-wp-02-review-owner-decisions.md` | **PASS** |
| No source/test/rules/l10n edits | none | **PASS** |
| `git diff --check` | exit 0 (only CRLF notices) | **PASS** |
| Commit / push / deploy | none | **PASS** |

### 20.3 Deliverable inventory

| File | Status |
| --- | --- |
| `anti-spoofing-wp-02-review-owner-decisions.md` | **Created by this review** |
| `anti-spoofing-phase-0-security-audit.md` | Pre-existing, unmodified |
| `anti-spoofing-phase-1-implementation-plan.md` | Pre-existing, unmodified |
| `anti-spoofing-wp-01-execution-report.md` | Pre-existing, unmodified |

### 20.4 Sign-off statement

This review:

- is **read-only**;
- makes **no** claim that any owner decision is approved;
- makes **no** claim that face verification exists or works;
- recommends **Option C** without deciding it;
- stops here.

**Awaiting owner decisions on D-01, D-03, D-04, D-12, and the sub-decisions D-01a…D-01e before any WP-02 implementation begins.**
