# WP-03 — Trusted Attendance Backend
## Architecture Investigation and Owner Decision Record

**Status:** Investigation complete. **No implementation performed.** Architecture selection is **OPEN**.
**Phase:** WP-03 (read-only architecture + specification)
**Repository:** `D:\Default Project\Attendance-main`
**Branch / HEAD at investigation start and end:** `ios-pwa` / `59fbea70ff4b1df6d79b895a858265ab4fed5c12`
**Produced artifacts:** this file only.

---

## Table of Contents

1. [Executive summary](#1-executive-summary)
2. [Scope, authority, and read-only compliance](#2-scope-authority-and-read-only-compliance)
3. [Method, evidence base, and skill disclosure](#3-method-evidence-base-and-skill-disclosure)
4. [Verified current-state baseline](#4-verified-current-state-baseline)
5. [Trust boundary analysis](#5-trust-boundary-analysis)
6. [Options A / B / C comparison](#6-options-a--b--c-comparison)
7. [Recommendation and rationale](#7-recommendation-and-rationale)
8. [Authentication and authorization design](#8-authentication-and-authorization-design)
9. [Trusted check-in contract](#9-trusted-check-in-contract)
10. [Trusted check-out contract](#10-trusted-check-out-contract)
11. [Server geofence and position evaluation](#11-server-geofence-and-position-evaluation)
12. [Server-owned evidence model and per-field ownership](#12-server-owned-evidence-model-and-per-field-ownership)
13. [Admin review: server replacement for the client transaction](#13-admin-review-server-replacement-for-the-client-transaction)
14. [Offline policy under a server boundary](#14-offline-policy-under-a-server-boundary)
15. [WP-04 QR contract interface (design only)](#15-wp-04-qr-contract-interface-design-only)
16. [Threat model — 18 scenarios](#16-threat-model--18-scenarios)
17. [Rules hardening sequence](#17-rules-hardening-sequence)
18. [Data model additions and migration compatibility](#18-data-model-additions-and-migration-compatibility)
19. [Idempotency, replay, and conflict semantics](#19-idempotency-replay-and-conflict-semantics)
20. [Failure states and recovery](#20-failure-states-and-recovery)
21. [Observability, audit, and privacy](#21-observability-audit-and-privacy)
22. [Smallest safe implementation sequence](#22-smallest-safe-implementation-sequence)
23. [Owner decision table — all OPEN](#23-owner-decision-table--all-open)
24. [Explicit no-implementation statement](#24-explicit-no-implementation-statement)

---

## 1. Executive summary

Today the acceptance of an attendance punch is decided **on the device**. The client samples its own GPS, decides that the fix is inside a site radius, stamps a local day bucket, and writes a document directly to `attendance/`. Firestore Security Rules validate *shape* and *clock plausibility* — field types, server-stamped timestamps, the 7-day offline window, day-bucket pinning, checkout-only mutations — but they never validate *position*. Rules also cannot validate position: the CEL expression language available to rules has no trigonometric functions, so a Haversine distance is not computable there.

That single fact decides the architecture: **the geofence, and therefore the acceptance decision, must move to a trusted server process.** Everything else in this report follows from it.

The recommendation is **Option A — Firebase Cloud Functions (2nd generation), HTTPS callables, Node/TypeScript, Admin SDK, region-pinned** — with Firestore Rules hardened in a sequenced, reversible order rather than switched off in one step. Option C (other Firebase-native surfaces) is rejected as a *substitute* for the same job, for two structural reasons: rules cannot do the math, and Firestore triggers are post-hoc (they observe a committed write and cannot deny it). Option B (a custom backend) is technically capable and would be preferable only if the organisation already operates a container platform, a release pipeline, and on-call rotation for it — none of which is evidenced in this repository.

The recommendation is deliberately modest in its security claim. A server-side geofence removes the *client's authority over the verdict*; it does not prove a body is on site. Coordinates can still be produced by a GPS spoofer that leaves no mock flag (the browser path cannot flag anything at all), an employee standing on site can relay a QR token to a colleague, and a determined attacker with a rooted device can call the callable directly. WP-03 converts a **one-line client edit** into **a defended server boundary plus an audit trail**; it does not make attendance unforgeable, and this report makes no such claim.

Two findings surfaced during verification that materially shape the sequencing, and both are new relative to the phase-0/phase-1 reports:

- **`attendanceCreateOk()` has no `keys().hasOnly(...)` guard** (`firestore.rules:265-277`). A client may therefore write *arbitrary additional fields* on create — including, once they exist, `presenceVerified`, `payrollEligible`, or approval-attribution keys. The same is true of `attendanceOfflineCreateOk()` (`:351-368`). Any design where the server reads an acceptance field from a document it did not itself write is therefore unsafe until this is closed. It must be closed **before** new server-owned fields exist in the schema.
- **`validSiteData()` bounds `radiusMeters` only by `> 0`** (`firestore.rules:160-170`), and sites are client-writable by admins. A single admin edit can turn any 100 m site into a 100 km site. Server-side geofencing without a server-side radius policy merely relocates the weakness.

Neither finding invalidates the recommendation; both change the order of work and both are recorded as OPEN decisions.

Every decision in this report is **OPEN**. Section 23 lists them with a recommended default, the trade-off, and the breakage risk. Recommendations are not approvals, and the final section states precisely what was *not* done.

---

## 2. Scope, authority, and read-only compliance

### 2.1 In scope

- Compare three backend options for making attendance acceptance server-authoritative.
- Specify authentication/authorization, check-in and check-out contracts, the server geofence, a server-owned evidence model, the server replacement for the current client-side admin-approval transaction, the rules-hardening order, the offline policy, and the WP-04 QR interface.
- Model 18 attack scenarios against the current and proposed designs.
- Present every decision to the owner as OPEN.

### 2.2 Explicitly out of scope

WP-04 (QR issuance/display implementation), WP-05 (device attestation), WP-06 (offline hardening beyond the interface), WP-07, WP-08. Any implementation, deployment, migration, backfill, rules edit, Storage change, or console change.

### 2.3 Read-only compliance

| Constraint | State |
| --- | --- |
| `functions/` or `cloudfunctions/` created | **No** — confirmed absent |
| `firebase.json` edited | **No** — still `hosting`, `firestore`, `flutter` only |
| `firestore.rules` edited | **No** |
| Flutter source, tests, migrations, config edited | **No** |
| Production writes / backfills / Storage changes | **No** |
| Commits, pushes, merges, branch changes, deployments | **No** |
| WP-01 preserved (mock-location gate intact) | **Yes** — untouched |
| WP-02 preserved (booleans face-verification-only, still `false`) | **Yes** — untouched |

The only filesystem change produced by this phase is this report. Section 24 enumerates this in detail.

---

## 3. Method, evidence base, and skill disclosure

### 3.1 Evidence discipline

Every claim below was checked against the current working tree, not against the phase-0 or phase-1 reports. Where the reports and the tree disagree, the tree wins and the divergence is recorded in §3.4.

### 3.2 Skills used

Skills were discovered by enumerating the installed skill directories under `C:\Users\PC-01\.config\opencode\skills`, reading each selected `SKILL.md` in full, reading the bundled references named by those skills, and applying them. The table records what each contributed.

| Skill | Read in full | Contribution to this report |
| --- | --- | --- |
| `firebase` | `SKILL.md` | Server-authority model, rules-vs-backend division of labour, callable vs trigger distinction, App Check posture, Admin SDK bypass semantics |
| `cc-skill-security-review` | `SKILL.md` | Threat-driven review structure, "deny by default" framing, authorization-at-the-endpoint rule, secrets handling |
| `api-security-best-practices` | `SKILL.md` | AuthN/AuthZ separation, idempotency keys, input validation order, error-code hygiene (§9, §10, §19) |
| `backend-security-coder` | `SKILL.md` | Server-side validation order, never-trust-the-payload rule, audit-log design (§8, §12, §21) |
| `api-and-interface-design` | `SKILL.md` | Contract shape, explicit versioning, stable error taxonomy, backward-compatible additive fields (§9, §10, §18) |
| `architecture-decision-records` | `SKILL.md` (no bundled resources) | ADR framing of §23: context, options, decision state, consequences |
| `attack-tree-construction` | `SKILL.md` + `resources/implementation-playbook.md` | Attack-tree method behind §16; "capability required" column; residual-risk honesty |
| `privacy-by-design` | `SKILL.md` | Data minimisation for stored coordinates and photos, retention framing (§21) |
| `flutter-expert` | `SKILL.md` | Client integration constraints: `cloud_functions` package, callable error mapping, offline queue interaction (§18, §20) |
| `e2e-testing-patterns` | `SKILL.md` + `resources/implementation-playbook.md` | Test strategy for §22: emulator-backed function tests, shadow-mode comparison, regression suite for AC-15 |

### 3.3 Skills unavailable — disclosed, not substituted silently

| Missing capability | Consequence | Mitigation in this report |
| --- | --- | --- |
| Firestore Rules emulator/test authoring skill | Rules changes in §17 cannot be prototype-verified here | Rules changes are specified, not authored; test requirements are stated as gates |
| Biometrics / liveness domain skill | Cannot assess face-verification revival | Not needed: D-12 (face verification retired) is binding and WP-02 already removed the path |
| Cloud cost-modelling skill | Cost figures are arithmetic estimates, not validated quotes | §6.2 states the model and flags volume as unknown (U-05) |
| `cost-optimization`, `nosql-expert`, `backend-architect` | Read but not central | Used only as cross-checks on §6 and §18 |

### 3.4 Divergences between the reports and the tree

| Report claim | Verified reality | Impact |
| --- | --- | --- |
| Phase-1 §11.2: `checkInVerified` "currently incorrect `true`"; AC-16 cites `:209,:377,:472` | WP-02 changed this. `attendance_service.dart:419` writes `false`; `:248` writes `false`; `:523` returns `false`. No `true` writer exists in `lib/`. | AC-16 is **satisfied for new writes**; only historical rows remain. Do not re-open WP-02. |
| Phase-1 §21: rules references `/firestore.rules:650-656`, `:854-873` | File is 995 lines; the attendance match is `:641-676`, review-apply helpers `:440-585`. Line numbers in the plan are stale. | Contract descriptions in this report use current lines. |
| Phase-1 §5: rules "shape-only" | True, but incomplete: create also has **no `hasOnly`**, so extra fields are unconstrained. | New finding G-01; changes sequencing (§17, §23 D-15). |

---

## 4. Verified current-state baseline

### 4.1 What exists

| Layer | Verified state | Evidence |
| --- | --- | --- |
| Backend | **None.** No `functions/`, no `cloudfunctions/`, no `functions` key in `firebase.json`, no `cloud_functions` dependency in `pubspec.yaml` | `firebase.json`; `pubspec.yaml:35-71` |
| Firestore rules | 995 lines; deployed shape validated by rules only | `firestore.rules` |
| App Check | Activated in code; enforcement **off**; debug provider in non-release | `lib/main.dart:43-53` + inline comment |
| Attendance read model | Owner, active admin (`admin`/`ceo`), or same-department manager | `firestore.rules:642-647` |
| Attendance write model | Owner + bound device, or admin; shape + clock guards | `firestore.rules:650-669` |
| Site model | Client-readable (active) / client-writable (admin only) | `firestore.rules:613-633` |
| Review model | Client transaction, admin-only, atomic via `getAfter()` | `firestore.rules:735-869` |
| Face verification | Retired; detection-only code unreachable in production | WP-02 execution report; `attendance_service.dart:419,248,523` |

### 4.2 The current online check-in path, precisely

1. `AttendanceCubit` samples position five times over a 700 ms cadence inside a 10 s window (`attendance_cubit.dart`, `_defaultPositionProvider`).
2. `LocationTrust` classifies the fix: `trusted` / `mocked` / `signalUnavailable`. The mock signal exists **only on Android**; Web and iOS < 15 always report `signalUnavailable` (`location_trust.dart`).
3. `SiteMatch` computes the three-way verdict from `d` and `accuracy`: `inside` requires `d + a <= R`; `outside` requires `d - a > R` and `a <= 50 m`; otherwise `boundary` (`site_match.dart:11-24`).
4. `AttendanceService.checkInWriteMap` spreads `record.toFirestore()` and overrides `checkInTime`/`createdAt` with `FieldValue.serverTimestamp()` (`attendance_service.dart:225-229`).
5. `record.toFirestore()` emits 16 keys (`attendance_record.dart:150-175`), including `distanceFromOffice` (**client-computed**, `attendance_service.dart:416`), `checkInLocation` (raw coordinates), and the two booleans.
6. The document id is `'${user.uid}_${today.millisecondsSinceEpoch}'` — local midnight (`attendance_service.dart:406`).
7. Rules accept it if: `userId` is a string, `date` is a timestamp, `createdAt == request.time`, `checkOutTime == null`, `status in ['present','late']`, `checkInVerified` is a bool, `checkInTime` within `[-5m, +2m]` of `request.time`, and `date <= checkInTime < date + 24h` (`firestore.rules:247-277`).

**Not checked anywhere on this path:** whether `checkInLocation` exists, whether it is near any site, whether `distanceFromOffice` is truthful, whether `checkInSiteId` names a real site, or whether the payload carries extra fields.

### 4.3 The current offline path, precisely

- Capture is local-only. `offline_capture.dart` selects a site, requires readings to converge (`maxReadingsSpreadMeters = 75.0`), applies `readingVerdict`, and persists an event plus a photo in local SQLite. It carries **no mock flag**.
- Sync is a client Firestore transaction (`offline_sync.dart:639` lines) with batch caps (20 events / 10 attempts), a profile gate, site re-match, and a 7-day/+2-minute window (`offline_tx.dart:15-18`).
- Rules accept the resulting write via `attendanceOfflineCreateOk` / `attendanceOfflineUpdateOk` (`firestore.rules:351-402`), which require the caller's own `uid_[0-9]+` document id, `origin == 'offline'`, a non-empty `deviceCheckInEventId`, `checkInTime == deviceEventTime`, `withinOfflineWindow` (strictly `< 7d`, strictly `< +2m`), day pinning, `checkInLocation is latlng`, and site id/name as strings.
- **No coordinate is validated.** `latlng` component access is not available in rules.

### 4.4 The current admin review path, precisely

- Employee pushes a frozen snapshot to `attendance_review_requests/{eventId}` — create-only, `ownerUid == requesterUid()`, 16 evidence keys + `status: 'pending'` + `requestedAt == request.time` (`firestore.rules:739-791`).
- Admin decides in one client transaction (`attendance_review_store.dart`): the decision update and the `attendance/` mutation commit together, bound by `getAfter()` and `decidedAt == request.time` (`firestore.rules:821-869`).
- Approval mirrors frozen evidence field by field and forces `checkInVerified == false`, `checkOutVerified == false` (`firestore.rules:509-511`).
- Coordinates are **not** mirrored — the rules comment explicitly notes the `latlng` accessor limitation and relies on site-id equality plus a type check (`firestore.rules:484-488`).

### 4.5 Verified weaknesses that survive WP-01/WP-02

| ID | Weakness | Evidence | Severity today |
| --- | --- | --- | --- |
| G-01 | Attendance create has no `hasOnly`; arbitrary extra fields accepted | `firestore.rules:265-277`, `:351-368` | Medium now; **Critical once server-owned acceptance fields exist** |
| G-02 | No server-side geofence; coordinates never validated by any trusted process | `firestore.rules` (absent), `attendance_service.dart:416` | Critical |
| G-03 | `distanceFromOffice` is client-computed and client-written | `attendance_service.dart:416` | Medium |
| G-04 | Site radius unbounded (`> 0`); sites client-writable by admins | `firestore.rules:160-170`, `:613-633` | Medium |
| G-05 | Review-request `serverDocId` unconstrained; coordinates not mirror-checkable | `firestore.rules:766-767`, `:484-488` | Medium |
| G-06 | `requesterIsBound()` proves only `boundDeviceId != null` | `firestore.rules:71-74` | Medium (by design; documented) |
| G-07 | Active admin may create a record for another `userId` in server-skew shape | `firestore.rules:650-656` + comment `:432-436` | Medium (legacy capability) |
| G-08 | Web/PWA has no mock signal and no attestation | `location_trust.dart`; phase-0 F-13 | High (unfixable in software) |

---

## 5. Trust boundary analysis

### 5.1 What the server can establish

Given a callable invocation, a trusted process can establish:

1. **Identity** — the Firebase ID token is verified; the `uid` is authentic.
2. **Account state** — `users/{uid}` exists, is `active`, and carries a role.
3. **Device binding claim** — that the stored `boundDeviceId` equals the submitted `deviceId` (not that the device *is* that device).
4. **Site geometry** — the site exists, is active, and has a radius the server itself validated.
5. **Distance** — the Haversine distance between submitted coordinates and site coordinates, computed server-side.
6. **Time** — `request.time`; the server clock is authoritative.
7. **Sequence** — whether a check-in already exists, whether a check-out already exists, whether a QR token is live and unconsumed.
8. **Payload consistency** — that the caller's claims do not contradict each other.
9. **Provenance of its own writes** — fields written with Admin SDK cannot be forged by a client *after* the rules are hardened.

### 5.2 What the server cannot establish

1. **That the coordinates describe the device's physical location.** The coordinates are an input. A spoofer that produces plausible in-radius numbers wins. The mock flag is a *signal*, not proof, and is absent on Web.
2. **That this device is the bound device.** `boundDeviceId` is a client-provisioned string.
3. **That the human operating the device is the account holder.** No biometric, no liveness, no supervisor witness.
4. **That the employee is on site** when a QR token is relayed by a colluder standing there.
5. **That a photo depicts the scene at the claimed time.** Photos are unauthenticated bytes at a Storage path.

### 5.3 Consequence for the design

Because (1)–(5) are unestablishable, the design must not pretend to *prove* presence. It must:

- remove the client's ability to *decide* (authority),
- make every decision *attributable* (audit),
- make honest failure *visible* rather than silent (evidence + status),
- and keep the residual risk documented so payroll, HR, and legal decisions are made with open eyes.

This is the exact posture the phase-0 audit demanded and the phase-1 plan proposed; nothing here weakens it.

### 5.4 Why rules cannot do the geofence

Firestore rules use CEL. CEL in that environment exposes `math` without trigonometric functions; there is no `sin`, `cos`, `atan2`, or `sqrt` over arbitrary values. Haversine therefore cannot be expressed. Any design that keeps the verdict in rules is invalid, independent of effort. This is not a preference; it is a capability boundary, and it is the strongest single argument for a server process.

---

## 6. Options A / B / C comparison

### 6.1 Option A — Firebase Cloud Functions (2nd gen), HTTPS callables

Node/TypeScript, Admin SDK, region-pinned, deployed from a new `functions/` tree. Client calls `httpsCallable`. Admin SDK bypasses rules, so the functions must perform the *entire* authorization themselves; rules are used only to deny clients, never to protect the server.

| Dimension | Assessment |
| --- | --- |
| Security | **Strongest available within the platform.** The verdict moves out of client reach. Full auth check per call. Atomic geofence + write + audit log in one transaction. Callable transport carries Firebase Auth automatically. App Check can be enforced per callable. |
| Cost | Blaze required. Invocations are metered; 2M/month free tier, then ~$0.40/M. Firestore reads/writes already metered and unchanged in kind. Real cost driver is **cold starts**, addressable with min-instances (paid). Estimate in §6.4. |
| Maintenance | Lowest of the three. No containers, no OS patching, no TLS, no load balancer. Cost: one new language/toolchain (Node/TS) in a Dart repository, plus `firebase-tools` deploy in CI. |
| Latency | Warm: ~100–300 ms added over a direct Firestore write. Cold: 1–3 s for 2nd-gen Node. Attendance is a deliberate user action with a spinner, so 300 ms is acceptable; 3 s is not, hence min-instances is an OPEN decision (D-14). |
| Compatibility | Flutter client needs `cloud_functions` (not currently a dependency). Web/PWA supported. Callable errors map cleanly onto the existing `AppException` messages. Existing `attendance/` documents and readers are untouched (additive fields only). |
| Migration complexity | **High (XL)** — new deployment surface, dual-write transition, forced-update gating, rollback plan. Not complex *technically*; complex *operationally*. |

### 6.2 Option C — Other Firebase-native surfaces (rules + triggers + Extensions)

Covers: rules-only hardening; Firestore `onCreate`/`onUpdate` triggers; scheduled functions; Firebase Extensions; Data Connect; App Check enforcement alone.

| Dimension | Assessment |
| --- | --- |
| Security | **Cannot close the core gap.** Rules cannot compute distance (no trig). Triggers fire *after* commit: they can only compensate (delete/flag), leaving a window where a forged record is readable, reportable, and payroll-visible, and leaving a race with the reader. A "deny" is impossible from a trigger. Rules-only hardening improves shape validation but the verdict stays client-side. |
| Cost | Lowest — triggers are cheap, rules are free. But it buys the wrong thing. |
| Maintenance | Low. |
| Latency | Zero added latency (asynchronous), which is exactly the problem: no synchronous verdict. |
| Compatibility | Perfect by construction. |
| Migration complexity | Low. |
| Verdict | **Rejected as a substitute.** Two sub-parts are still useful *inside* Option A: App Check enforcement and trigger-based anomaly detection as a *secondary* signal (§21). |

### 6.3 Option B — Custom backend (Cloud Run / VM / external)

Own HTTP service, Firebase Admin SDK for token verification and Firestore access, own deployment pipeline, own secrets, own observability stack.

| Dimension | Assessment |
| --- | --- |
| Security | Equivalent to A **if implemented correctly**. Slightly larger surface: hand-rolled token verification, CORS, rate limiting, TLS termination, container image supply chain. More places to get it wrong. |
| Cost | Cloud Run scales to zero; realistically comparable to A at low volume, cheaper at high volume. But requires image builds, registry storage, and (for a VM) idle cost. |
| Maintenance | **Highest.** OS/runtime patching, dependency CVEs in the base image, deployment rollback, on-call. No evidence in this repository that the organisation operates this. |
| Latency | Comparable; cold starts exist here too. |
| Compatibility | Client must call a REST endpoint with a bearer token instead of a callable. More client code, more error mapping. |
| Migration complexity | Highest — a second platform to operate, secure, and staff. |
| Verdict | Technically viable, **not recommended** absent an existing container platform and ops rotation. Would become the better choice if the organisation later needs non-Firebase integrations or data residency outside the Firebase region. |

### 6.4 Comparative table

| Criterion | A — Cloud Functions | B — Custom backend | C — Firebase-native only |
| --- | --- | --- | --- |
| Server-authoritative verdict | **Yes** | Yes | **No** |
| Synchronous deny | **Yes** | Yes | **No** (triggers are post-hoc) |
| Can compute Haversine | **Yes** | Yes | **No** |
| Atomic verdict + write + audit | **Yes** | Yes (multi-doc txn) | Partial |
| New platform to operate | No (managed) | **Yes** | No |
| New language in repo | Node/TS | Node/TS or Go | None |
| Client change size | Medium (`cloud_functions`) | Medium-high (REST) | None |
| Time to first safe increment | ~1 sprint | ~2–3 sprints | N/A |
| Rollback | Redeploy previous function version + re-enable rules branch | Redeploy image + DNS | Configuration only |
| Cost floor | Blaze + cold-start tuning | Container hosting | Free |
| Residual spoofing risk | **Unchanged** (GPS spoof, relay, rooted) | Unchanged | Unchanged + verdict forgery |

**Cost arithmetic (estimate, not a quote).** Monthly invocations ≈ `employees × 2 × working_days`. At 200 employees × 2 × 22 = 8,800 invocations/month, plus review decisions; Firestore reads add ~3 per invocation. This sits far inside the free tier; the only real charge risk is min-instances. Actual headcount and peak concurrency are **unknown** (U-05) and must be supplied by the owner before a budget is approved.

---

## 7. Recommendation and rationale

**Recommended: Option A — 2nd-generation Cloud Functions, HTTPS callables, Node/TypeScript, Admin SDK, region-pinned to the nearest region serving the workforce.**

Rationale, in order of weight:

1. **It is the only option that closes the actual defect** (G-02) at acceptable operational cost. Option C cannot close it at all. Option B can, but costs a platform the organisation does not visibly operate.
2. **Admin SDK bypasses rules, which is a feature here.** The function owns the write. Rules are reduced to "clients may not write", which is simple, testable, and cannot be reasoned around.
3. **Atomicity is native.** Geofence evaluation, attendance mutation, QR consumption, and audit append commit in one Firestore transaction. The current review flow already proves this pattern works in this codebase (`getAfter()` binding), so the team is not learning a new concept.
4. **Rollback is a deploy, not a migration.** The previous function version plus the previous rules branch restores prior behaviour without touching data.
5. **It keeps the door open.** Nothing in Option A blocks a later move to Option B if data-residency or integration requirements change; the contracts in §9–§10 are transport-agnostic by design.

Five callables are specified:

| Callable | Purpose | WP |
| --- | --- | --- |
| `attendanceCheckIn` | Online check-in, server-verified | WP-03 |
| `attendanceCheckOut` | Online check-out, server-verified | WP-03 |
| `submitOfflineAttendance` | Offline event batch ingestion on sync | WP-03 (interface), WP-06 (hardening) |
| `decideAttendanceReview` | Admin verdict + atomic application | WP-03 |
| `getAttendancePolicy` | Server-owned thresholds for client UX parity | WP-03 (support) |

---

## 8. Authentication and authorization design

### 8.1 Authentication

- Transport: HTTPS callable → Firebase Auth ID token verified by the runtime. No custom token parsing.
- App Check: verified when the owner enables enforcement (D-16). Until then the callable *records* the App Check verdict but does not deny on it — denying before coverage is measured would lock out supported clients (phase-0 F-05, F-19).
- Anonymous auth is rejected: an `uid` with no `users/{uid}` document fails at step 3 below.

### 8.2 Mandatory authorization sequence (every callable, in this order)

1. App Check verdict recorded (deny only when D-16 is enabled).
2. Auth present; `request.auth.uid` non-null.
3. `users/{uid}` exists and `status == 'active'` (missing `status` reads as active, matching rules).
4. Self-action check: the target `userId`/`ownerUid` **must** equal `request.auth.uid`, except for the two audited admin paths in §8.3.
5. Bound-device check: `users.boundDeviceId` non-null and equal to the submitted `deviceId`. Missing binding is a hard failure on this path (the rules' current behaviour, made explicit).
6. Role check for privileged actions: `role in ['admin','ceo']`, read from the server-side document, never from the payload.
7. Action/state transition legality (§19).
8. Site existence, `isActive == true`, radius within the server policy bound.
9. Coordinate range, accuracy bound, fix freshness.
10. Haversine under the accuracy policy (§11).
11. Time window (online: server skew; offline: 7 d / +2 min).
12. QR validity (when WP-04 is live).
13. Idempotency resolution (§19).
14. Atomic write: attendance mutation + evidence + audit append.

**Rule:** a failure at any step aborts before any write. There is no partial success.

### 8.3 Privileged paths, made explicit and audited

| Actor | Allowed action | Constraint |
| --- | --- | --- |
| Employee | own check-in / own check-out / own offline sync | steps 1–14 |
| Admin (`admin`/`ceo`) | `decideAttendanceReview` | **never** on their own request; decision + application atomic; attributed |
| Admin | `deleteAttendance` (if D-11 keeps it) | separate audited callable; never a client write |
| Admin | create/update `attendance_sites` | client-allowed today; proposed server-mediated with a radius bound (D-20) |

Two hard rules that close live gaps:

- **No self-approval.** `decideAttendanceReview` rejects `request.auth.uid == ownerUid`. Today an admin who is also an employee can approve their own offline event, because rules only require `isAdmin()` (`firestore.rules:821-834`).
- **No admin fabrication of another user's punch.** The legacy `attendanceCreateOk` admin branch (`firestore.rules:650-656`) disappears at lockdown. If the business needs a manual correction, it becomes `manual_admin` via a callable with a mandatory reason and an audit entry — never a silent write.

---

## 9. Trusted check-in contract

**Callable:** `attendanceCheckIn`
**Region:** pinned (D-13). **Runtime:** Node 20 (D-13). **Concurrency:** default.

### 9.1 Request

```jsonc
{
  "siteId": "string",                 // required
  "latitude": 30.123456,              // required, -90..90
  "longitude": 31.123456,             // required, -180..180
  "accuracyMeters": 12.5,             // required, > 0
  "fixTimestampMs": 1762800000000,    // required, device clock, advisory
  "mocked": false,                    // required on Android; null elsewhere
  "mockedSource": "android|web_unavailable|ios_unavailable|desktop",
  "provider": "gps|network|fused|unknown",
  "qrToken": "string|null",           // WP-04; null until then
  "deviceId": "string",               // required
  "clientEventId": "uuid-v4",         // required, idempotency key
  "clientClaimedDistanceMeters": 42.0 // optional, analytics ONLY
}
```

### 9.2 Server-derived outputs (never accepted from the client)

`checkInTime = request.time`; `createdAt = request.time`; `date` computed server-side as the local-midnight bucket of `request.time` in the configured zone; `distanceFromOffice` = server Haversine; `checkInSiteId`/`checkInSiteName` from the site document; `checkInPresenceVerified`; `checkInVerificationMethod`; `presenceStatus`; `payrollEligible`; `serverEvaluatedAt`; `policyVersion`; `checkInDistanceMeters`; `checkInEvidence`; `checkInDeviceId`; `clientEventId` echo.

### 9.3 Never trusted

`checkInVerified`, any presence boolean, `distanceFromOffice`, `date`, `status`, `isAuthorized`, any approval-attribution key.

### 9.4 Behaviour

| Condition | Result |
| --- | --- |
| Not authenticated / inactive / unbound | `failed-precondition` (inactive), `permission-denied` (unbound) |
| Site missing or inactive | `failed-precondition` |
| Coordinates out of range, `accuracyMeters <= 0` or `> maxAccuracyMeters` | `invalid-argument` |
| `mocked == true` | `permission-denied` with `mock_location` reason detail |
| `mocked == null` (no signal) | **accepted**, recorded as `signalUnavailable` — absent signal is not evidence of fraud (preserves WP-01) |
| `d + a <= R` (confident inside) | accept, `presenceStatus = accepted` |
| boundary (`d - a <= R < d + a`) | `presenceStatus = needs_review`, write as pending — **or** reject entirely (D-17) |
| `d - a > R` | `permission-denied` with `out_of_range` and the server distance |
| Existing accepted check-in for the day | `already-exists` |
| Same `clientEventId` replayed | `alreadyAccepted` (idempotent success) |
| Same `clientEventId`, different payload | `conflict` |
| `checkInTime` > +2 min from server | `failed-precondition` `clock_skew` |

### 9.5 Error taxonomy

`unauthenticated`, `permission-denied`, `failed-precondition`, `invalid-argument`, `already-exists`, `resource-exhausted`, `aborted`, `internal`. Every error carries a machine-readable `reason` and a stable user-facing message; the client maps `reason`, never the string.

---

## 10. Trusted check-out contract

**Callable:** `attendanceCheckOut`

Input as §9.1 plus `serverDocId` (optional) and no `siteId` requirement (the checkout site is resolved from the submitted coordinates; a mismatch with the check-in site is allowed and recorded).

Additional server rules:

- The daily record must exist with a check-in and **no** check-out. The check-out fields, and only those, are mutated.
- `checkOutTime = request.time`, and `>= checkInTime` (mirrors `firestore.rules:294-295`).
- `checkOutVerified` remains `false` (face verification retired, D-12). **This callable must never write `true`.**
- `checkOutPresenceVerified`, `checkOutVerificationMethod`, `checkOutDistanceMeters`, `checkOutEvidence`, `checkOutDeviceId` are server-derived.
- Idempotency: same `clientEventId` → `alreadyAccepted`; already checked out → `already-exists`.

**Preserved invariant:** the check-out write may not touch `checkInTime`, `date`, `createdAt`, or the check-in evidence. This is the property that currently freezes history (`firestore.rules:283-296`), and the server must reproduce it exactly.

---

## 11. Server geofence and position evaluation

### 11.1 Distance

```
R = 6_371_008.8 m
φ1, λ1 = site; φ2, λ2 = fix
Δφ = φ2 − φ1 ; Δλ = λ2 − λ1
a = sin²(Δφ/2) + cos φ1 · cos φ2 · sin²(Δλ/2)
d = 2R · atan2(√a, √(1−a))
```

Double precision, metres. Deterministic and unit-testable against known point pairs.

### 11.2 Accuracy policy

The client's three-way verdict (`site_match.dart`) exists to avoid punishing honest employees at the edge of a site. The server must keep that benefit while not accepting an arbitrarily imprecise fix.

| Verdict | Server rule | Recommended action |
| --- | --- | --- |
| `inside` | `d + min(a, aCap) <= R` and `a <= aMax` | accept |
| `boundary` | `d - min(a, aCap) <= R < d + min(a, aCap)` | `needs_review` (or reject) — D-17 |
| `outside` | `d - min(a, aCap) > R` | reject, with server-computed distance |

`aMax` (max acceptable accuracy) and `aCap` (max accuracy credited) are **owner decisions** (D-15), recommended defaults **100 m** and **50 m** respectively. `50 m` matches the existing `maxAccuracyForOutsideRejectMeters` constant, so the server is never *more* permissive than today's client rejection rule.

### 11.3 Radius policy

- Reject `radiusMeters <= 0` (already required by rules).
- **New:** reject `radiusMeters > maxSiteRadiusMeters` (recommended default **1,000 m**, D-15b). Without this, an admin edit to one site disables the geofence for everyone.
- The site radius is resolved **server-side from the site document**, never from the payload.
- If the site document's coordinates are outside valid ranges, fail closed (`failed-precondition`), do not guess.

### 11.4 Fix freshness

`|request.time - fixTimestampMs| <= maxFixAge` (recommended default **120 s**, D-18). A stale fix means the coordinates describe a past location. Note the device clock is user-writable, so this is a *sanity* check, not a security control — the security control is that the write time is `request.time` regardless.

### 11.5 Explicit non-goal

The geofence does not detect a spoofed fix that is inside the radius. It cannot. It converts "client says it is inside" into "server independently computed the distance for coordinates the client supplied". The residual risk is stated in §16 for every scenario that depends on it, and is not eliminated by any variant of this design.

---

## 12. Server-owned evidence model and per-field ownership

### 12.1 Ownership classes

- **C** — client may supply (validated, never trusted for acceptance).
- **S** — server writes; client writes must be rejected by rules and by the callable.
- **D** — derived by the server from other fields.
- **F** — frozen at creation; immutable thereafter.

### 12.2 Existing `attendance` fields

| Field | Owner today | Owner after WP-03 | Notes |
| --- | --- | --- | --- |
| `userId` | C | S (must equal auth uid, except audited admin path) | `F` |
| `userName` | C | **D** (from `users/{uid}`) | Prevents name spoofing in reports |
| `department` | C | **D** (from `users/{uid}`) | Currently client-supplied; a forged department changes manager read scope |
| `date` | C (day bucket) | **D** (server local-midnight of `request.time`) | `F`; removes the device-clock dependency entirely |
| `checkInTime` | C (serverTimestamp) | S (`request.time`) | `F` |
| `checkOutTime` | C (serverTimestamp) | S (`request.time`) | checkout-only mutation |
| `checkInLocation` | C (raw GeoPoint) | **C** (input) / **S** (echoed) | `F`; distance is S |
| `checkOutLocation` | C | C / S | |
| `checkInPhotoUrl` | C | C (path validated) | unauthenticated bytes |
| `checkOutPhotoUrl` | C | C | |
| `distanceFromOffice` | **C (computed on device)** | **D (server Haversine)** | G-03 closed |
| `checkInSiteId` | C | **D** (resolved site) | `F` |
| `checkInSiteName` | C | **D** (snapshot) | `F` |
| `checkOutSiteId` | C | D | |
| `checkOutSiteName` | C | D | |
| `status` | C | **D** (`present`/`late` from server time + policy) | |
| `checkInVerified` | C, always `false` | **S, always `false`** | face-verification-only, D-01 binding |
| `checkOutVerified` | C, always `false` | **S, always `false`** | same |
| `createdAt` | C (serverTimestamp) | S | `F` |

### 12.3 New server-owned fields

| Field | Owner | Semantics |
| --- | --- | --- |
| `checkInPresenceVerified` | S | server concluded the presence evidence was sufficient at check-in |
| `checkInVerificationMethod` | S | `qr_plus_gps` \| `qr_offline_captured` \| `attested_gps` \| `gps_only` \| `manual_admin` \| `legacy_unverified` |
| `checkOutPresenceVerified` | S | same for check-out |
| `checkOutVerificationMethod` | S | same enum |
| `presenceStatus` | S | `pending` \| `accepted` \| `needs_review` \| `rejected` |
| `payrollEligible` | D | `false` while `pending`/`needs_review`/`rejected`; `true` only `accepted` |
| `serverEvaluatedAt` | S | `request.time` of the decision |
| `policyVersion` | S | which ruleset produced the verdict |
| `checkInDistanceMeters` | D | authoritative distance |
| `checkOutDistanceMeters` | D | same |
| `clientClaimedDistanceMeters` | C (copied by S) | **analytics only**, never acceptance |
| `checkInEvidence` | S | `{accuracy, fixTimeMs, mocked, mockedSource, provider, qrChallengeId, qrRedeemedAt, deviceId, appCheckVerdict}` |
| `checkOutEvidence` | S | same shape |
| `checkInDeviceId` | S | bound device that punched |
| `checkOutDeviceId` | S | same |
| `clientEventId` | S (echo) | idempotency |
| `checkInApprovedBy/At` | S (admin branch) | existing keys, unchanged |
| `checkOutApprovedBy/At` | S (admin branch) | existing keys, unchanged |

### 12.4 Non-negotiable invariants

1. `checkInVerified` and `checkOutVerified` are **face verification only** and remain **`false`** on every path the server writes (D-01, D-03 binding). `presenceStatus` is the presence verdict; the two must never be conflated in code, reports, or UI.
2. A server-owned field is written **only** by the server; rules must reject it from any client write (`hasOnly` on create and update).
3. `payrollEligible` is derived, never set independently.
4. No field is ever rewritten on an accepted record. Corrections are new, audited decisions.
5. Historical documents are never migrated. They read as `legacy_unverified` by absence of `presenceStatus` (D-04).

---

## 13. Admin review: server replacement for the client transaction

### 13.1 What exists

`attendance_review_store.dart` runs a client transaction: read request → verify `pending` → write decision → apply to `attendance/` → rely on `getAfter()` in rules to prove atomicity. It is well constructed, but the *deciding process* is the admin's browser, and the *evidence* is whatever the employee froze at submission time.

### 13.2 What replaces it

**Callable:** `decideAttendanceReview({eventId, decision: 'approved'|'rejected', note})`

Server steps, one Firestore transaction:

1. Auth: `role in ['admin','ceo']`, active, and **`request.auth.uid != request.ownerUid`** (no self-approval — new).
2. Read `attendance_review_requests/{eventId}`; require `status == 'pending'`.
3. Re-validate the frozen evidence: owner exists and is active; `dayBucket`/`deviceEventTime` still inside the review window; coordinates in range; site resolves; **server recomputes Haversine** and applies the same accuracy policy as §11 — this is the piece the client-side approval never did.
4. If `approved` and the recomputed verdict is `outside`, refuse with `failed-precondition` (`evidence_out_of_range`) and write nothing. If `boundary`, downgrade to `needs_review` or refuse per D-17.
5. Write the decision: `status`, `decidedBy`, `decidedByName`, `decidedAt = request.time`, `decisionNote` (≤ 200).
6. Apply to `attendance/{serverDocId}`: create for a check-in (only if absent), update for a check-out (only if no checkout yet). Mirror frozen evidence field by field, **including the coordinates** — possible server-side, and impossible in rules (`latlng` component access is unavailable; `firestore.rules:484-488`).
7. Append `attendance_decisions/{decisionId}` with the verdict, the recomputed distance, the policy version, and the actor.
8. Never accept a client-supplied distance, verdict, or actor name.

### 13.3 Why this is strictly better

| Property | Today (client transaction) | After |
| --- | --- | --- |
| Who decides | admin browser | trusted process |
| Distance re-checked at approval | **no** | **yes** |
| Coordinates mirrored | **no** (rules limitation) | **yes** |
| Self-approval possible | **yes** (admin is `isAdmin()`) | **no** |
| Decision audit beyond the request doc | no | `attendance_decisions` append-only |
| Atomic | yes (`getAfter()`) | yes (transaction) |
| Replay | blocked by `decidedAt == request.time` | blocked by status + server time |

### 13.4 Compatibility

The `attendance_review_requests` documents, their 16 frozen keys, and the `pending → approved|rejected` lifecycle are unchanged. Only the *writer* of the decision moves. Existing decided requests remain readable and are not rewritten. The client review cubit switches from `store.decide()` to the callable; its state machine and UI do not change.

---

## 14. Offline policy under a server boundary

### 14.1 Preserved, unchanged

| Policy | Value | Source |
| --- | --- | --- |
| Maximum offline event age | **7 days**, strict (`< 7d`) | `offline_tx.dart:16`, `firestore.rules:321-325` |
| Future tolerance | **+2 minutes**, strict | `offline_tx.dart:17`, `firestore.rules:324` |
| Clock-skew parity (online) | 10 minutes | `attendance_service.dart:270`, `offline_tx.dart:19` |
| Review submission window | 216 h (~9 d) / +5 min | `firestore.rules:808-813` |
| Batch cap / attempts | 20 events / 10 attempts | `offline_tx.dart:18-19` |

**No evidence in this investigation justifies changing any of these.** D-06 remains open as an owner preference, with "keep 7 days" as the recommendation, because shortening it penalises employees with genuinely poor connectivity while a spoofer who controls the device can always re-spoof.

### 14.2 The design question, stated plainly

Offline events are captured on a device with no network and synced later. There are two ways to place them behind a server boundary:

| Variant | Description | Security | Compatibility |
| --- | --- | --- | --- |
| **O-1 Direct write (today)** | Client transaction writes `attendance/` on sync; rules validate shape + window | Weak: coordinates and site are whatever the device saved | Perfect |
| **O-2 Callable sync** | `submitOfflineAttendance` accepts a bounded batch; server validates each event, recomputes distance, writes, returns per-event outcomes | **Strong**: same verdict logic as online, per-event audit | Requires client change; queue semantics preserved |

**Recommendation: O-2**, shipped behind the same callable boundary as online, with the *local* capture path unchanged. The local queue, SQLite schema, photo store, and denial classification stay as they are; only the flush step changes from "transaction into Firestore" to "callable, then apply outcomes".

### 14.3 What must be honest about offline evidence

- A locally captured event carries **no mock flag**. The server cannot retroactively attest it. The honest outcome for an offline event that cannot be independently supported is `needs_review`, never `accepted` (phase-0 F-07, phase-1 §7 honesty rule). This preserves the WP-02 decision that `pending_review` is not payroll-eligible until approved (D-03).
- An offline event may become `accepted` only when the server finds acceptable independent evidence — e.g. a QR token captured while online and bound to the same event (WP-04/WP-06), or a policy-approved attestation path (WP-05). WP-03 provides the *field* (`checkInVerificationMethod`) and the *policy seam*; it does not invent the evidence.
- `needs_review` events continue to be published to `attendance_review_requests` exactly as today, and the decision path is the §13 callable.

### 14.4 Ordering and conflicts

The existing `OfflineTxDecider` already models `create` / `alreadyAccepted` / `checkout` / `conflict` / `noCheckIn` as pure functions. The server reimplements the same decision table, and the client keeps its local copy as a *pre-check* (fast feedback), never as authority. Divergence between the two is a bug to be logged, not a security event.

---

## 15. WP-04 QR contract interface (design only)

WP-04 is not implemented here. This section fixes the **interface** so WP-03's callables do not need to change when WP-04 lands, and so the offline path can carry a token from day one.

### 15.1 `qr_challenges/{challengeId}`

| Field | Type | Owner | Semantics |
| --- | --- | --- | --- |
| `challengeId` | string | S | 128-bit random, base32, 26 chars |
| `siteId` | string | S | bound site |
| `action` | string | S | `in` \| `out` \| `any` |
| `issuedAt` | timestamp | S | `request.time` |
| `expiresAt` | timestamp | S | `issuedAt + ttlSeconds` |
| `status` | string | S | `live` → `redeemed` \| `expired` \| `revoked` |
| `redeemedAt` | timestamp? | S | set on redemption |
| `redeemedBy` | string? | S | uid |
| `displaySessionId` | string? | S | issuing display device |
| `policyVersion` | string | S | |

### 15.2 Contract properties the callables rely on

1. `qrToken` in the check-in/check-out payload is the `challengeId`, nothing more. No signed blob, no JWT — the server looks it up.
2. Redemption happens **inside** the attendance transaction: `status == 'live'` → `redeemed`, `redeemedAt = request.time`, `redeemedBy = uid`. A second use fails on the status check, atomically.
3. `action` must match the callable; `siteId` must equal the resolved site.
4. Expiry: recommended TTL **60 s** (D-02/D-05 carry-over, still OPEN).
5. `qrToken` is **optional** in WP-03. `checkInVerificationMethod` records `gps_only` when absent, `qr_plus_gps` when present. No callable changes when WP-04 ships.
6. Offline: a token captured while online can be stored with the event and redeemed at sync **only if still `live`** — which a 60 s TTL makes almost impossible. This is why `qr_offline_captured` requires a *separate* WP-06 design (one-time signed offline token with a longer, bounded validity). WP-03 does not pretend otherwise.

### 15.3 Honest limitation

A QR token proves *a token was present at the site*, not *the employee was*. An on-site colleague can photograph the display and forward it. Mitigations are rate limiting, short TTL, single-use redemption, and anomaly detection — never prevention. D-09 (accept residual relay risk) stays OPEN.

---

## 16. Threat model — 18 scenarios

Scenarios 1–12 are the audited threat list (T-01…T-12) re-verified against the current tree. Scenarios 13–18 are additional scenarios surfaced by this investigation; each is grounded in a verified code path (G-01…G-08). "Before" = today. "After" = with WP-03 implemented as specified. No row claims elimination of a threat that the design cannot eliminate.

| # | Scenario | Capability required | Existing protection (verified) | Proposed mitigation | Residual risk | Owning WP |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Mock-location app selected (Blue Map) | Android Developer Options | **None** on the online path before WP-01; WP-01 now rejects `mocked` | Server re-checks the claim and rejects `mocked == true`; absence of signal is recorded, not treated as fraud | A spoofer that suppresses the flag, and the entire Web/PWA path, still pass | WP-01 (client), WP-03 (server echo) |
| 2 | Modified client writes in-range coordinates | Employee credentials + patched APK | Rules shape-only; no distance check | Callable computes Haversine; direct client writes denied at lockdown | Patched client can call the callable with spoofed coordinates; server cannot tell | WP-03 |
| 3 | Direct Firestore SDK write with employee token | Employee credentials | Rules shape + clock; **create has no `hasOnly`, no location requirement** | Deny client create/update; close `hasOnly` gap first | None once locked down | WP-03 |
| 4 | Offline event queued with spoofed in-range coordinates | App usable offline | `needsReview` ignores provenance; rules check only day/window | Server re-evaluates distance at sync; no independent evidence → `needs_review` | A spoofed but in-range offline event with no token stays reviewable, not auto-accepted | WP-03, WP-06 |
| 5 | PWA geolocation override / DevTools sensor | Browser | `isMocked` hardcoded false; no signal | Server geofence is the only check; evidence records `web_unavailable` | **Cannot be detected.** Only QR/attestation reduces it | WP-03, WP-04, WP-05 |
| 6 | Clock manipulation to forge a day | Device settings | NTP guard (fails open) + 5m/2m server skew + day pin | Server derives `date` from `request.time`; device clock becomes irrelevant to the day bucket | None for the day bucket | WP-03 |
| 7 | Replay an old offline event | Local DB access | 7-day window + `uid_[0-9]+` id | Server enforces the same window + `clientEventId` ledger | Replay inside the window of a genuinely valid event is indistinguishable from a retry | WP-03 |
| 8 | Account sharing across devices | Two devices | `boundDeviceId` = android id / vendor id / browser id | Server compares submitted `deviceId` to the stored binding | Client-chosen ids; a copy of the browser profile reproduces the id | WP-05 |
| 9 | Emulator / rooted device / runtime hooks | Technical skill | **None** | Out of scope; recorded as residual | Undetected; a rooted device can produce any payload | WP-05 |
| 10 | Admin approves a fabricated review request | Admin account | Bind-to-document only; **no distance re-check; self-approval allowed** | Server recomputes distance, refuses out-of-range evidence, forbids self-approval, writes an audit row | A colluding admin can approve an in-range fabricated event — now visibly and attributable | WP-03 |
| 11 | GPS jamming / relay (real RF) | Hardware | None | None | Undetected; no software control exists | Documented residual |
| 12 | VPN while on site | VPN app | None | **None — deliberately.** VPN is not fraud | Must not be treated as a signal | N/A (correct by construction) |
| 13 | First-time binding to an attacker-chosen `deviceId` | Fresh account with `boundDeviceId == null` | `firstBindingAllowed(uid)` permits the owner to set any string | Server records the binding timestamp and device label; anomaly on rebinding; no client-side enforcement | The id remains unverifiable; a fresh account can choose a memorable id | WP-05 |
| 14 | Review-request forgery (wrong owner / arbitrary `serverDocId`) | Employee credentials | `ownerUid == requesterUid()`, `eventId` echoed, create-only (`:754-791`) | Preserved; server re-validates and additionally requires `serverDocId` to match the owner's day-key pattern | An employee can still target a doc id they own — no cross-user impact | WP-03 |
| 15 | Replay an approved request to rewrite attendance | Admin session replay | `decidedAt == request.time` + `getAfter()` binding (`:821-869`) | Preserved; status transition is one-way; server uses the same `request.time` binding | None demonstrated | WP-03 |
| 16 | Photo evidence substitution (old photo, other person's photo) | Storage write access to a permitted path | `photoUrl` length only; path is `attendance/$uid/offline/$eventId.jpg` | Path validated server-side; photo bound to `eventId` and echoed into evidence | Bytes are unauthenticated; an old photo at the same path is undetectable without a hash manifest | WP-03 (binding), WP-06 (hash) |
| 17 | Site-geometry tampering (admin enlarges radius) | Admin account or stolen admin session | `radiusMeters > 0` only (`:160-170`) | Server enforces `maxSiteRadiusMeters`; site writes proposed to move server-side with an audit row | An admin within the bound can still widen a site to the maximum | WP-03, D-20 |
| 18 | Attendance deletion / evidence erasure | Admin account | Admin-only delete (`:673-675`), no audit beyond Firestore history | Proposed audited `deleteAttendance` callable or removal of delete entirely (D-11) | Without audit, deletion is silent; Firestore history is not a compliance record | WP-03, D-11 |

### 16.1 Attack tree — "obtain an accepted attendance record without being on site"

```
GOAL: accepted record without being on site
├── Forge the client claim
│   ├── Mock location .................. T-01, T-05   → blocked on Android, undetectable on Web
│   ├── Patched client / direct SDK .... T-02, T-03   → blocked by callable + rules lockdown
│   └── Emulator / root ................ T-09         → undetected
├── Forge the evidence
│   ├── Spoof in-range coordinates ..... T-02, T-04   → undetected if plausible
│   ├── Replay an old event ............ T-07         → blocked inside window
│   └── Substitute a photo ............. T-16         → undetected without hashes
├── Abuse the human process
│   ├── Relay a QR token ............... §15.3, D-09  → mitigated, not prevented
│   ├── Admin collusion / self-approve . T-10         → attributively blocked, not prevented
│   └── Account sharing ................ T-08         → blocked for honest devices only
└── Abuse the record lifecycle
    ├── Delete the evidence ............ T-18         → OPEN (D-11)
    └── Enlarge the site radius ........ T-17         → bounded by policy
```

The tree is the honest summary: WP-03 cuts the largest branch (client-authoritative verdict) and makes the remaining branches *visible*. It does not empty the tree.

---

## 17. Rules hardening sequence

Rules changes are the highest-risk part of this work because a mistake locks out real employees. The order below is deliberately incremental and each step is independently reversible. **None of it is performed in this phase.**

### 17.1 Principle

Admin SDK bypasses rules. Therefore "hardening" means *removing client permission*, not *adding server permission*. The server needs no rules grant.

### 17.2 Sequence

| Step | Rules change | Why now | Behaviour visible to users | Rollback |
| --- | --- | --- | --- | --- |
| **R-0** | Add `keys().hasOnly([...])` to `attendanceCreateOk()` and `attendanceOfflineCreateOk()` (closing **G-01**) | Must precede any server-owned field, otherwise a client can pre-seed `presenceVerified` / `payrollEligible` | None for the current client — it writes exactly the 16 known keys | Revert the two functions |
| **R-1** | Add the new server-owned keys to the *update* `hasOnly` denylist (they are already excluded by `attendanceUpdateOk`'s narrow allowlist; verify offline/review branches) | Prevents smuggling via the checkout path and the review-apply path | None | Revert |
| **R-2** | Keep all legacy client branches intact while the callables are in shadow mode | Zero risk; observation only | None | N/A |
| **R-3** | After check-in flips to the callable and the minimum client version gate (D-08) is met: deny client `create` on `attendance` | Removes the forgery path | Old clients that have not updated break — hence the gate | Re-enable create branch |
| **R-4** | After check-out flips: deny client `update` | Same | Same | Re-enable |
| **R-5** | After the review callable is live: deny the `reviewApply*` branches | The admin transaction no longer exists | Admin app must be updated | Re-enable |
| **R-6** | After offline sync flips: deny `attendanceOfflineCreate/UpdateOk` | Same | Old clients must update | Re-enable |
| **R-7** | Optional: deny direct client writes to `attendance_sites` (D-20) | Bounds radius tampering | Admin site UI must use a callable | Re-enable admin branch |

### 17.3 Non-negotiable ordering constraints

1. **R-0 before any new field is written by the server.** Otherwise the server may read a value a client planted.
2. **R-3/R-4 after the callables are live and the version gate is enforced.** Otherwise the app cannot write attendance at all.
3. **R-5 after `decideAttendanceReview` is live.** The phase-1 plan already identified this (`§21.3`); it remains correct.
4. **R-6 after offline sync flips**, and only when the offline queue can survive a callable failure without losing events.
5. **Never simultaneous.** One step per release, with a measured observation window.

### 17.4 What rules keep doing (and must not lose)

- Read scoping: owner / active admin / same-department manager (`:642-647`).
- The 5-minute-past / 2-minute-future skew guard (`:247-250`).
- The 7-day / +2-minute offline window (`:321-325`).
- Day-bucket pinning (`:256-263`, `:329-336`).
- Checkout-only mutation and the no-re-checkout guard (`:283-296`).
- Review evidence immutability and one-way decision (`:754-834`).
- `faceProfiles` denial.

These are defence in depth. Removing client write permission does not remove them; several remain necessary for the review-read path and for the audited admin operations.

---

## 18. Data model additions and migration compatibility

### 18.1 Additive only

Every new field is additive. No field is renamed, retyped, or repurposed. `AttendanceRecord.fromFirestore` already tolerates missing keys, so old documents read cleanly and new documents remain readable by old clients (the old client simply ignores the new keys).

### 18.2 New collections

| Collection | Purpose | Client access |
| --- | --- | --- |
| `attendance_decisions/{decisionId}` | append-only decision audit | admin read; server write |
| `qr_challenges/{challengeId}` | live token ledger (WP-04) | none (server only) |
| `device_attestations/{uid}` | latest attestation verdict (WP-05) | none (server only) |

### 18.3 Historical data

- **Not migrated. Not backfilled. Not rewritten** (D-04 binding).
- Rows without `presenceStatus` are `legacy_unverified`. Reports treat them accordingly; they are never presented as face-verified.
- `checkInVerified: true` on legacy rows is factually wrong (pre-WP-02 GPS-only), and remains visible as such. Correcting it would destroy audit integrity.

### 18.4 Client compatibility

| Client | Reads | Writes |
| --- | --- | --- |
| Current Flutter (this tree) | fine | fine until R-3 |
| Older production clients | fine | break at R-3 unless the version gate is enforced |
| New client (callables) | fine | callable only |

The `cloud_functions` package is **not** currently a dependency (`pubspec.yaml`), so the client change is a real, scheduled task — not a config toggle.

### 18.5 Reporting and payroll

`presenceStatus` and `payrollEligible` are additive. Downstream payroll consumption is **unknown** (U-06) and must be confirmed before any report changes behaviour. Until confirmed, `payrollEligible` is written but not consumed.

---

## 19. Idempotency, replay, and conflict semantics

### 19.1 Keys

| Path | Idempotency key | Uniqueness scope |
| --- | --- | --- |
| Online check-in | `clientEventId` (uuid v4) | per uid |
| Online check-out | `clientEventId` | per uid |
| Offline event | `eventId` (existing local id, immutable) | per uid |
| Review decision | `eventId` + `pending` status | global |
| QR redemption | `challengeId` status transition | global |

### 19.2 Decision table (server)

| Existing state | Incoming | Result |
| --- | --- | --- |
| no doc | check-in `E1` | create, `accepted`/`needs_review` |
| doc, `clientEventId == E1` | check-in `E1`, same payload | `alreadyAccepted`, no write |
| doc, `clientEventId == E1` | check-in `E1`, different payload | `conflict`, no write |
| doc, `clientEventId == E2` | check-in `E2` | `already-exists` |
| doc, no checkout | check-out `E3` | update checkout fields |
| doc, `checkoutEventId == E3` | check-out `E3` | `alreadyAccepted` |
| doc, `checkoutEventId == E4` | check-out `E3` | `conflict` |
| no doc | check-out | `failed-precondition` `no_check_in` |
| request `approved` | decision again | `failed-precondition` `already_decided` |

### 19.3 Replay protection

- Server time is the only clock. `decidedAt`/`serverEvaluatedAt` are `request.time`.
- A replayed callable invocation with the same key is a no-op returning the prior outcome.
- A replayed *transaction* cannot occur: the server does not accept client-supplied timestamps as authority.
- A replayed offline event inside the 7-day window is treated as a retry, which is correct — it is the same event. A replayed *different* event with a fresh id is normal operation.

---

## 20. Failure states and recovery

| Failure | User-visible | Data state | Recovery |
| --- | --- | --- | --- |
| Callable cold start > 10 s | spinner, then timeout | nothing written | retry; min-instances (D-14) |
| Network loss mid-call | "could not record" | nothing written (transaction abort) | client falls back to offline capture |
| `unauthenticated` | sign-in prompt | nothing | re-auth |
| `permission-denied` (mock) | explicit message | nothing | employee must disable mock |
| `out_of_range` | server distance shown | nothing | employee moves; or offline capture + review |
| `clock_skew` | existing `clockMismatchMessage` | nothing | fix device time |
| `already-exists` | "already checked in/out" | unchanged | none needed |
| `conflict` | "submission conflict" | unchanged | surface event id to support |
| Firestore transaction contention | retry, then error | nothing | server retries with backoff (bounded) |
| Site misconfigured (NaN / out of range) | `failed-precondition` | nothing | admin fixes site |
| Callable deployed but rules not yet hardened | normal | normal | expected during transition |
| Rules hardened before callable live | **writes fail** | nothing | roll back rules (R-3/R-4 reversal) |
| Review approval with out-of-range evidence | admin sees refusal with distance | request stays `pending` | admin rejects, with a note |
| Function region mismatch | `not-found` / `internal` | nothing | verify region pinning (D-13) |

**Recovery principle:** the callable is fail-closed for the decision and fail-safe for the data. A failure never leaves a half-written record; the transaction is the unit.

---

## 21. Observability, audit, and privacy

### 21.1 Audit

`attendance_decisions/{decisionId}` (append-only): `{decisionId, eventId, ownerUid, actorUid, actorRole, action, verdict, serverDistanceMeters, accuracyMeters, siteId, policyVersion, decidedAt, note}`. Client has no write path; admin read only.

### 21.2 Metrics

Invocation count/latency/error rate per callable; verdict distribution (`accepted`/`needs_review`/`rejected`); mock-flag rate; `signalUnavailable` rate; out-of-range rate per site; conflict rate; review queue depth and age. Alerts: error rate > 2 % over 15 min; `permission-denied` spike; cost anomaly (D-14).

### 21.3 Secondary anomaly detection (not a control)

A scheduled function may compute: duplicate punches across accounts at the same coordinates within minutes, impossible travel (> 300 km/h), repeated `needs_review` from one device, rebinding churn. These **flag for review**; they never accept, reject, or block. The current client-side fraud detector is admin-triggered and non-persistent (F-15); moving it server-side makes it usable, but it remains a signal.

### 21.4 Privacy

- Coordinates and photos are personal data. Minimise: store what the decision needs, not a breadcrumb trail.
- Retention is **OPEN** (D-07 / D-21). Recommendation: attendance coordinates retained with the attendance record (payroll/legal basis), photos retained only while a review is pending and for a bounded period after.
- Egypt Law 151/2020 applies (phase-0 §privacy). Documentation of purpose, retention, and access is an owner/legal task, not an engineering one.
- `clientClaimedDistanceMeters` exists for fraud analytics; if it is never analysed, do not store it (data minimisation).

---

## 22. Smallest safe implementation sequence

Each step is independently deployable and independently reversible. Nothing beyond S-0 is authorised by this report.

| Step | Work | Production risk | Gate |
| --- | --- | --- | --- |
| **S-0** | Owner approves: architecture (A), region/runtime, billing, cost cap, and D-13…D-22 defaults | none (paper) | §23 sign-off |
| **S-1** | Create `functions/` skeleton: shared validation lib (Haversine, accuracy, window, transitions), pure unit tests, no deploy | none | review |
| **S-2** | Deploy `attendanceCheckIn` + `attendanceCheckOut` in **shadow mode**: evaluate, log the would-be verdict, write nothing | none to users | shadow data compared against client verdicts for ≥ 1 week |
| **S-3** | Rules **R-0** (`hasOnly` on create) only | none expected | rules tests + one release |
| **S-4** | Flip **check-in** to the callable; keep legacy rules branch; monitor | low | error rate, verdict distribution |
| **S-5** | Flip **check-out** | low | same |
| **S-6** | Ship `decideAttendanceReview`; switch admin app; then rules **R-5** | medium | review queue drains; no self-approvals |
| **S-7** | Ship `submitOfflineAttendance`; flip sync; then rules **R-6** | medium-high | queue survives callable failures |
| **S-8** | Enforce minimum client version (D-08); rules **R-3/R-4** | high | version adoption measured |
| **S-9** | Remove legacy branches; optional `attendance_sites` server write (D-20); audit retention live | low | post-lockdown audit |

**Why this order:** shadow first proves the server and client agree before the server has authority; rules hardening trails the callable by one full release so a rollback restores a working app; the version gate precedes the lockdown so no supported employee is stranded.

**Rollback at every step:** redeploy the prior function version; revert the specific rules function; no data migration to undo.

---

## 23. Owner decision table — all OPEN

Nothing below is approved. Each row states the recommendation, the trade-off, the cost/security impact, and what breaks if the choice differs.

| ID | Decision | Recommended default | Trade-off | Cost / security impact | Breakage risk if changed | State |
| --- | --- | --- | --- | --- | --- | --- |
| **D-10** | Approve a backend at all (Blaze billing, budget) | **Approve Option A** | No backend → forgery stays trivial | +$0–20/mo at plausible volume; closes G-02 | App unchanged if declined; risk unchanged | **OPEN** |
| **D-13** | Region + runtime + generation | Nearest region to workforce; Node 20; 2nd gen | Wrong region → latency + data residency questions | Minor cost; latency ±100 ms | Region change later = redeploy + possible client pin change | **OPEN** |
| **D-14** | Min instances / cold-start budget | `min-instances = 0` initially; revisit if p95 > 2 s | Warm instances cost money while idle | Direct cost; UX | Higher cost, better UX | **OPEN** |
| **D-15** | Max acceptable accuracy (`aMax`) and credited accuracy (`aCap`) | `100 m` / `50 m` | Tighter → rejects honest edge cases; looser → accepts sloppy fixes | Security vs fairness | Threshold change = policy version bump, no code change | **OPEN** |
| **D-15b** | Max site radius (`maxSiteRadiusMeters`) | `1,000 m` | Larger → more permissive; smaller → sites must be re-checked | Bounds G-04 | Existing sites above the bound fail closed until fixed | **OPEN** |
| **D-17** | Boundary verdict handling | `needs_review` (not silent reject) | Review volume vs fairness | More admin load; fewer false rejections | Changing to reject is a policy flag | **OPEN** |
| **D-18** | Max fix age | `120 s` | Stale fix → false reject | Minor | Policy flag | **OPEN** |
| **D-19b** | Offline ingestion path | **O-2 callable sync** | Client change + callable on flush | Stronger verdict; more moving parts | Sticking with O-1 leaves offline forgery open | **OPEN** |
| **D-20** | Site geometry: server-mediated writes | Move site create/update behind a callable with an audit row | Admin UX change | Closes G-04/G-17 | Admin UI must change | **OPEN** |
| **D-21** | Evidence retention + PII scope (merges D-07) | Coordinates with the record; photos until review + 90 d | Storage cost vs privacy exposure | Privacy/legal exposure | Longer retention = more exposure | **OPEN** |
| **D-11** | Admin deletion of attendance | **Remove client delete; audited server callable or none** | Operational correction vs audit integrity | Deletion becomes attributable | Removing delete may block a real workflow | **OPEN** |
| **D-16** | App Check enforcement timing | Activate after coverage measurement; never as the sole control | Enforcement breaks unregistered clients | Security add; availability risk | Enforcing early locks out clients | **OPEN** |
| **D-08** | Forced-update policy (minimum client version) | Enforce before R-3/R-4 | Older clients blocked | Required for a safe lockdown | Lockdown without a gate strands users | **OPEN** |
| **D-22** | Self-approval ban | **Ban** (`auth.uid != ownerUid`) | Admin who is also an employee cannot self-review | Small operational cost; real integrity gain | Allowing it reopens T-10 | **OPEN** |
| **D-02** | QR on native too, or PWA-only (carried) | PWA-mandatory first; native later | Consistency vs friction | Cost + support | Reversing later means a second rollout | **OPEN** |
| **D-05** | QR display offline behaviour (carried) | Fail closed; short grace | Continuity vs assurance | Security | Loosening reopens relay | **OPEN** |
| **D-06** | 7-day offline window (carried) | **Keep 7 days** — no evidence justifies change | Longer = wider fraud window; shorter = penalises poor connectivity | No change | Changing alters `offline_tx.dart` + rules together | **OPEN** |
| **D-09** | Accept QR relay/collusion residual (carried) | Accept + monitor | No software fix | Documented risk | N/A | **OPEN** |
| **D-23** | `payrollEligible` consumption | Write the field; **do not consume** until U-06 is resolved | Reporting change vs unknown downstream | Payroll accuracy | Consuming early could change pay incorrectly | **OPEN** |
| **D-24** | Legacy admin create-for-another-user capability (G-07) | Remove at lockdown; replace with audited `manual_admin` | Operational convenience vs forgery surface | Closes a real hole | Removing may break an undocumented workflow | **OPEN** |
| **D-03** | `pending_review` payroll treatment (closed by WP-02, restated) | Exclude until approved — **binding** | — | — | — | **CLOSED (WP-02)** |
| **D-01 / D-04 / D-12** | Boolean semantics / historical rows / face retired (closed by WP-02, restated) | Binding | — | — | — | **CLOSED (WP-02)** |

### 23.1 Unknowns that block approval (not decisions)

| ID | Unknown | Why it matters |
| --- | --- | --- |
| U-01 | Billing plan / Functions availability | Hard prerequisite |
| U-03 | App Check provider state and quotas | D-16 timing |
| U-05 | Headcount, peak concurrency | Cost and cold-start budget |
| U-06 | Whether payroll reads Firestore or an export | D-23 |
| U-07 | Whether admins use the in-app review queue | Whether R-5 is safe |
| U-09 | Legal retention constraints | D-21 |
| U-10 | Whether PWA users can move to a native build | D-02 sequencing |

---

## 24. Explicit no-implementation statement

This phase produced **analysis and specification only**. Specifically, it did **not**:

1. Create `functions/`, `cloudfunctions/`, or any backend source tree.
2. `firebase init functions`, install Node dependencies, or add `cloud_functions` to `pubspec.yaml`.
3. Edit `firebase.json`.
4. Edit `firestore.rules` in any way.
5. Deploy, or invoke any deployment command.
6. Write to any Firestore collection, Storage bucket, or production database.
7. Run a migration, backfill, or bulk update.
8. Change any Firebase Console setting (billing, App Check, regions, quotas).
9. Modify any Flutter source file, test, migration, or configuration.
10. Modify WP-01's mock-location gate.
11. Modify WP-02's `checkInVerified`/`checkOutVerified` semantics, values, or evidence guard; the booleans remain face-verification-only and remain `false`.
12. Revive face recognition, liveness, or any biometric path.
13. Begin WP-04, WP-05, WP-06, WP-07, or WP-08.
14. Commit, push, merge, rebase, create a branch, or open a pull request.
15. Create any file other than this report.

### 24.1 Preservation of prior work

| Prior work | State |
| --- | --- |
| WP-01 mock-location gate | Intact — no code touched |
| WP-02 boolean semantics (D-01/Option C) | Intact — `false` on every active path |
| WP-02 `pending_review` non-eligibility (D-03) | Intact |
| WP-02 `legacy_unverified` history (D-04) | Intact |
| WP-02 face retirement (D-12) | Intact |
| Offline policy 7 d / +2 min | Intact — recorded, not changed |
| Git branch / HEAD | Unchanged (`ios-pwa` / `59fbea70`) |

### 24.2 What this report does not claim

- It does not claim attendance can be made unforgeable.
- It does not claim a server geofence proves physical presence.
- It does not claim the residual risks in §16 are acceptable — that is the owner's judgement (D-09).
- It does not claim the recommended defaults in §23 are approved.

---

## Closing: recommendation, open decisions, smallest safe step

**Recommended architecture:** Firebase Cloud Functions (2nd gen), region-pinned HTTPS callables with the Admin SDK, executing five callables (`attendanceCheckIn`, `attendanceCheckOut`, `submitOfflineAttendance`, `decideAttendanceReview`, `getAttendancePolicy`), with Firestore Rules reduced — over several releases — from "validate the client's verdict" to "deny the client's write".

**Why it wins:** it is the only option that can compute the geofence synchronously and atomically, it needs no new platform, and its rollback is a redeploy rather than a data migration. It also tells the truth: it moves authority, not physics.

**Open decisions required before any code:** D-10 (approve a backend), D-13 (region/runtime), D-14 (cold-start budget), D-15/D-15b/D-17/D-18 (thresholds), D-19b (offline ingestion), D-20 (site writes), D-21 (retention), D-11 (deletion), D-16 (App Check), D-08 (version gate), D-22 (self-approval), plus carried D-02/D-05/D-06/D-09 and D-23/D-24. All are **OPEN**; the recommendations are recommendations.

**Smallest safe first step:** S-0 — owner approval of the architecture and the threshold defaults. Then S-1 (build the validation library with pure unit tests, deploy nothing), then S-2 (deploy in shadow mode and compare verdicts against the live client for a week before the server is given any authority).

**Unauthorised:** everything in §24. No implementation, no deployment, no rules change, no data change, no source change.

**Stopping here.** Awaiting explicit owner approval of the architecture and each OPEN decision before any work package proceeds.
