# WP-03 Addendum — Owner-Approved Mock-GPS Review Flow and Offline Pending Capture

**Document type:** Addendum to `anti-spoofing-wp-03-architecture-and-owner-decisions.md`
**Status:** Owner-approved product behaviour, recorded. **Not implemented. Not deployed.**
**Date:** 2026-11-11
**Branch / HEAD at time of writing:** `ios-pwa` / `59fbea7`
**Authority:** This addendum records five owner decisions (D-25 … D-29). It does **not** approve the WP-03 architecture, does **not** close any decision marked OPEN in the base report, and does **not** authorise implementation.

---

## Purpose and standing

The base WP-03 report (`anti-spoofing-wp-03-architecture-and-owner-decisions.md`) specified a hard rule inherited from WP-01: a positively mocked location fix terminates the attendance attempt and nothing is recorded. The owner has now approved a different product behaviour: a mocked fix must still produce an auditable, reviewable, permanently non-payroll-eligible record, and must never be silently dropped.

This document specifies that behaviour precisely enough to implement later, and does nothing else. It is written against **Option A only** (Firebase Cloud Functions, 2nd gen, five HTTPS callables), because that is the architecture the base report recommends — but Option A remains **unapproved** (D-10 OPEN). If the owner chooses Option B or C, §6's callable-ownership table is the part that must be re-derived; §1 through §5 and §7 through §9 remain valid because they describe *behaviour and evidence*, not transport.

### What changed in the product contract

| ID | Previously (WP-01 / base WP-03) | Now (owner-approved) |
| --- | --- | --- |
| Mock fix, online | Hard block. `MockLocationDetectedException` aborts the attempt (`offline_capture.dart:616-620`, `:625-630`). Nothing recorded. | Attempt is accepted for **review**, never for attendance. Incident created. Attendance never verified, never payroll-eligible. |
| Mock fix, offline | Same hard block; nothing persisted. | Event persisted durably with the original mock signal intact; survives restart; uploaded on reconnect; classified `pending_review`; never silently discarded or sanitised. |
| Employee copy | Explicit mock warning implied. | No prominent mock warning, no disclosure of the detection mechanism, and no false success message. |
| Admin surface | Review queue for offline `needs_review` only. | Review queue plus a linked, immutable security incident with the technical signal and both timestamps. |

### What did **not** change

- `checkInVerified` / `checkOutVerified` remain **face-verification-only** and remain `false` (`attendance_service.dart:248`, `:419`, `:523`; `attendance_tx_store.dart:102`). No mock or review flow may set them.
- `pending_review` is **not payroll-eligible** until approved (D-03, CLOSED by WP-02). Binding here.
- `legacy_unverified` history is untouched (D-04, CLOSED).
- Face verification stays retired (D-12, CLOSED).
- The offline policy is untouched: 7-day strict maximum, +2-minute future tolerance, 10-minute online skew parity, 20-event / 10-attempt batch caps (`offline_tx.dart:16-19`; `firestore.rules:321-325`).
- The server geofence remains the only authority for `d + a <= R` (`site_match.dart`), and rules still cannot compute it: CEL has no trigonometric functions and `latlng` has no component accessor (`firestore.rules:484-488`).
- `R-0` (`hasOnly` on `attendanceCreateOk` and `attendanceOfflineCreateOk`, `firestore.rules:265-277`, `:351-368`) still has to precede any server-owned field. This addendum adds **no** client-writable attendance field.

---

## Table of contents

1. [Approved requirements](#1-approved-requirements)
2. [Online suspicious flow](#2-online-suspicious-flow)
3. [Offline suspicious flow](#3-offline-suspicious-flow)
4. [State-transition model](#4-state-transition-model)
5. [Data and evidence model](#5-data-and-evidence-model)
6. [Callable ownership and trust boundaries](#6-callable-ownership-and-trust-boundaries)
7. [Employee and admin UX](#7-employee-and-admin-ux)
8. [Security threat analysis and residual risks](#8-security-threat-analysis-and-residual-risks)
9. [Acceptance criteria and test matrix](#9-acceptance-criteria-and-test-matrix)
10. [Updated decision ledger](#10-updated-decision-ledger)
11. [Remaining approvals and blockers](#11-remaining-approvals-and-blockers)
12. [Explicit no-implementation statement](#12-explicit-no-implementation-statement)

---

## 1. Approved requirements

Each requirement is owner-approved and traceable to a decision in §10. Requirement IDs are stable and should be referenced from code comments, tests, and the eventual pull request.

### 1.1 Online mock GPS (approved)

| ID | Requirement |
| --- | --- |
| **AR-01** | A positively mocked location fix must **not** hard-block the attendance submission. It must route the attempt through the suspicious-attendance review flow. |
| **AR-02** | The attempt is recorded as **untrusted / awaiting review**. It must never be marked verified. It must never be marked approved by the act of submitting. |
| **AR-03** | A **separate security incident** must be created and linked to the attempt. Incident type is exactly `mock_location_detected`. |
| **AR-04** | The attempt is **not payroll-eligible** before an authorised decision. |
| **AR-05** | An authorised admin reviews the evidence and decides `approved` or `rejected`. Only that decision can make the attendance countable. |
| **AR-06** | The incident describes a **technical signal**, not proof of intent. No field, label, or report may assert that the employee spoofed deliberately. |

### 1.2 Offline, including mock GPS (approved)

| ID | Requirement |
| --- | --- |
| **AR-07** | The attempt is saved **locally, durably**, before any network operation is attempted. |
| **AR-08** | The **original mock signal and its evidence are preserved**. The client must never silently discard, overwrite, or sanitise the mock signal, the coordinates, the accuracy, or the device time. |
| **AR-09** | While the event exists only on the device it is `pending_sync`. **Local persistence is not server acceptance** and must never be presented as such. |
| **AR-10** | On reconnect the event is submitted through the **trusted server flow**. After ingestion, a suspicious event is classified `pending_review`. |
| **AR-11** | The attempt and the security incident stay **separately linked records**. The incident is not a field on the attendance record and is not a status on the queue row. |
| **AR-12** | **Sync success never auto-approves.** A successful upload of a suspicious event produces `pending_review`, never `approved`. |

### 1.3 Employee-facing behaviour (approved)

| ID | Requirement |
| --- | --- |
| **AR-13** | No prominent red mock-location warning. No disclosure of the exact detection mechanism, the signal source, the platform capability matrix, or the incident type. |
| **AR-14** | The employee must **not be misled**. Neutral, accurate status is required, e.g. "Saved on this device — waiting for synchronization." |
| **AR-15** | Local storage must be distinguishable from server acceptance in the UI. |
| **AR-16** | "Attendance successful" (or any equivalent definitive success) must **not** be shown while the attempt is pending. |
| **AR-17** | Security details are visible only in the authorised admin UI. |

### 1.4 Admin-facing behaviour (approved)

| ID | Requirement |
| --- | --- |
| **AR-18** | Show employee identity and the check-in / check-out type. |
| **AR-19** | Show the **original attempt timestamp** and the **received / sync timestamp** as two distinct, labelled values. |
| **AR-20** | Show the mock signal and its source/platform. |
| **AR-21** | Show coordinates and accuracy, with an **explicit** missing/unavailable indication. Never invent or infer accuracy. |
| **AR-22** | Show device identity and evidence metadata, subject to the retention policy (D-21 OPEN). |
| **AR-23** | Show incident status and the linked attempt, plus the decision and its audit history. |
| **AR-24** | Do not invent evidence. Absent data is rendered absent. |

### 1.5 State model (approved scope)

| ID | Requirement |
| --- | --- |
| **AR-25** | The canonical lifecycle is exactly `pending_sync`, `pending_review`, `approved`, `rejected`. |
| **AR-26** | The model must also define retry, duplicate submission, app restart, expired queue, and failed upload behaviour. |
| **AR-27** | `pending_sync` is **never** represented as a server-side state. It exists only on the device. |
| **AR-28** | Upload success is not approval. |

---

## 2. Online suspicious flow

### 2.1 What happens today (verified)

```text
readPosition() ──▶ mock flag raised
   └─ offline_capture.dart:616-620  → rethrow MockLocationDetectedException
   └─ offline_capture.dart:625-630  → trust.isPositivelyMocked → throw
```

`LocationTrustStatus.mocked` is documented as "Always a hard rejection" (`location_trust.dart:12-30`). The attempt is destroyed. There is no record, no queue row, no incident, and no way for an admin to know it happened.

### 2.2 Approved flow

```text
employee taps check-in
        │
        ▼
acquire fix ──▶ LocationTrustEvaluator.evaluate()
        │
        ├── trusted ──────────────▶ normal path (unchanged)
        ├── invalid ──────────────▶ existing "bad reading" retry logic (unchanged)
        └── mocked ───────────────┐
                                  ▼
                    capture the attempt, do NOT abort
                                  │
                                  ▼
                    attendanceCheckIn  (or attendanceCheckOut)
                                  │
                    ┌─────────────┴──────────────┐
                    ▼                            ▼
   attendance_review_requests/{eventId}   attendance_security_incidents/{incidentId}
   status = 'pending'                     incidentType = 'mock_location_detected'
   reviewReason = generic vocabulary      full technical signal
   (owner-readable)                       (admin-readable only)
                    │
                    ▼
   NO attendance/ document is written at this point
```

### 2.3 Step-by-step contract

| # | Step | Owner | Requirement |
| --- | --- | --- | --- |
| 1 | Acquire a fix and evaluate trust exactly as today | Client | AR-01 |
| 2 | On `mocked`, stop treating the exception as terminal. Build the attempt payload with the trust verdict attached. | Client | AR-01, AR-08 |
| 3 | Submit to `attendanceCheckIn` / `attendanceCheckOut` with a `clientEventId` (uuid v4). | Client | AR-02 |
| 4 | Server authenticates, authorises, validates shape, and derives everything derivable. The client's `mocked` claim is treated as **adverse evidence**: a self-reported mock can never be accepted. | Server | AR-02 |
| 5 | Server writes `attendance_review_requests/{eventId}` with `status='pending'`, `requestedAt=request.time` (server-stamped), and a **generic** `reviewReason`. | Server | AR-02, AR-17 |
| 6 | Server writes `attendance_security_incidents/{incidentId}` with the full signal, `incidentType='mock_location_detected'`, and `eventId` as the link. | Server | AR-03, AR-11 |
| 7 | Server writes **no** `attendance/` document. | Server | AR-02, AR-04 |
| 8 | Client shows neutral pending copy. | Client | AR-13, AR-16 |
| 9 | Admin reviews and decides. Approval creates the attendance record; rejection creates nothing. | Server | AR-05 |

### 2.4 Why no `attendance/` document is written at submission

Four reasons, in order of importance:

1. **A `pending_review` attendance document is a live hazard for legacy readers.** The base report's rule is that reports must exclude it (D-03). A document that does not exist cannot leak into an unfiltered report, an ad-hoc console query, or an export script that nobody audited.
2. **Same-day document collision.** The attendance document id is `<uid>_<localMidnightEpochMs>`. Writing a `pending_review` document at 09:00 blocks the legitimate create path at 10:00 when the employee is actually on site (`attendanceCreateOk` rejects a second create; `offlineDocIdOk` pins the id, `firestore.rules:341-343`). A suspicious attempt must not destroy the employee's ability to make a clean one.
3. **It reuses the existing, already-audited lifecycle.** `attendance_review_requests` is create-only, evidence-immutable, one-way-decided, and its approval is bound to the attendance mutation (`firestore.rules:707-734`, `:854-873`). No new lifecycle is invented.
4. **It keeps `attendance/` meaning "accepted fact."** That is the invariant the whole report rests on.

### 2.5 Explicit non-goals of the online flow

- It does **not** claim the server detected the mock. The server cannot. The signal is client-reported.
- It does **not** block the employee from trying again. A second attempt is a second `clientEventId` and a second decision.
- It does **not** write `checkInVerified` / `checkOutVerified`. Those remain `false` and face-only.
- It does **not** make the event payroll-eligible, at any point before a decision.

---

## 3. Offline suspicious flow

### 3.1 What happens today (verified)

`offline_capture.dart` aborts the whole attempt on a mocked fix (`:616-620`, `:625-630`). Nothing reaches SQLite.

The persisted model is also missing the signal: `OfflineEvent.toMap()` (`offline_event.dart:413-447`) has **no** trust, mock, or signal field. The only related fields are coordinates, accuracy, `siteCacheStale`, `deviceId`, and `origin` (`:200-201`, defaulted to `'offline'` at `:233`). Therefore "preserve the original mock signal" is not implementable without an additive schema change.

### 3.2 Approved flow

```text
offline, no connectivity
        │
        ▼
acquire fix ──▶ evaluate trust
        │
        ├── trusted ────────────▶ existing capture path (unchanged)
        └── mocked ─────────────┐
                                ▼
        write ONE durable SQLite row containing:
          - the normal event fields
          - locationTrustStatus = 'mocked'   (new column)
          - trustSignalSource / trustSignalPlatform / capturedAtMs (new columns)
          - the original coordinates, accuracy, device time, deviceId
                                │
                                ▼
        status = pending_sync        ◀── device-local only, never a server state
                                │
        app restart / crash / failed upload ──▶ stays pending_sync (retry)
                                │
        reconnect ──▶ submitOfflineAttendance (bounded batch)
                                │
                ┌───────────────┼────────────────┬──────────────────┐
                ▼               ▼                ▼                  ▼
          accepted        pending_review      conflict           rejected
       (clean evidence)  (mock / suspect)    (dup / no check-in)  (expired)
                │               │
                ▼               ▼
        local synced     local needsReview + attendance_review_requests
                         + attendance_security_incidents
                                │
                         decideAttendanceReview
                                │
                        approved ─┴─ rejected
```

### 3.3 Step-by-step contract

| # | Step | Owner | Requirement |
| --- | --- | --- | --- |
| 1 | On `mocked`, the attempt is **not** aborted. The capture layer records the verdict instead of throwing. | Client | AR-07, AR-08 |
| 2 | The row is written to SQLite inside the existing transaction, with the trust columns populated. Coordinates, accuracy, device time, `dayBucket`, `serverDocId`, `eventId`, and `deviceId` are frozen exactly as today (`offline_event.dart:108-124`). | Client | AR-07, AR-08 |
| 3 | The row is **never** marked `synced` on insert. Insertion is not acceptance. | Client | AR-09 |
| 4 | Status is `pending_sync`. The UI says "Saved on this device — waiting for synchronization." | Client | AR-09, AR-14, AR-15 |
| 5 | On flush, each event is submitted with its immutable `eventId`. The client's trust verdict travels with it as a **claim**. | Client | AR-10 |
| 6 | Server validates shape, window, ownership, site, and recomputes distance. It never trusts the client's distance, site resolution, or verdict. | Server | AR-10 |
| 7 | If the claim is `mocked`, or any other suspicious condition holds, the server returns `pending_review` and writes the review request and the incident. | Server | AR-10, AR-11 |
| 8 | The client mirrors the outcome: `needsReview` locally, or `synced` when the server returned `accepted`. It does **not** invent a decision. | Client | AR-12, AR-27 |
| 9 | A later decision updates the local row's `adminDecision` and, on approval, moves the local status to `synced` (see §4.5, D-34 OPEN). | Client | AR-05 |

### 3.4 Never-sanitise rule

The following are prohibited at every layer:

- Clearing `locationTrustStatus` before upload.
- Rewriting coordinates to the site centroid, or "snapping" to the geofence.
- Filling a null accuracy with a default.
- Recomputing `deviceEventTimeMs` at upload time.
- Dropping `siteCacheStale` because the site has since been refreshed.
- Discarding a mocked row because it "would be rejected anyway".

If a field is unknown, it stays unknown and is rendered as unknown (§7.2, AR-21/AR-24).

### 3.5 Expired queue

An event that crosses the 7-day strict window before any successful upload cannot produce countable attendance. It must still not vanish silently (AR-08). The disposition is an OPEN decision (D-32); the two candidate behaviours are:

| Option | Behaviour | Consequence |
| --- | --- | --- |
| **X-1 (recommended)** | Submit as **incident-only**. Server records `mock_location_detected` (if applicable) and rejects attendance with `expired_evidence`. | Evidence survives, incident is visible, no payroll effect. Requires one new `submitOfflineAttendance` outcome and an incident write path that does not depend on an attendance-eligible event. |
| **X-2** | Mark `expired` locally, keep the row (never delete), and surface it in the employee's queue as "not submitted". | Simple; evidence never leaves the device; an admin never sees it. |

X-1 is recommended because the approved requirement is that the attempt and the incident are linked *records*, which presupposes the incident reaches the server. X-2 leaves the incident permanently invisible. Neither option is approved yet.

---

## 4. State-transition model

### 4.1 The four canonical states

| Canonical state | Meaning | Where it lives | Payroll-eligible |
| --- | --- | --- | --- |
| `pending_sync` | Captured on this device, not yet acknowledged by the server. | Device SQLite only. **Never** a server value. | No |
| `pending_review` | Server has the attempt; it is untrusted and awaiting an authorised decision. | `attendance_review_requests.status == 'pending'` + open incident; mirrored locally as `needsReview`. | No |
| `approved` | Server has accepted the attendance, either automatically for clean evidence or by an authorised decision. | `attendance/` exists; decision recorded if human. | Yes, subject to D-23 |
| `rejected` | An authorised decision refused the attempt. No attendance exists. | Decision fields on the request; incident closed as reviewed. | No |

### 4.2 Projection onto the existing code (do not invent new strings)

| Canonical | Local enum / storage | Server value |
| --- | --- | --- |
| `pending_sync` | `OfflineEventStatus.pending` → `'pending'` (`offline_event.dart:33-38`), plus the in-flight sub-state `'uploading'` | none |
| `pending_review` | `OfflineEventStatus.needsReview` → `'needs_review'` | `attendance_review_requests.status = 'pending'` |
| `approved` | `OfflineEventStatus.synced` → `'synced'` **and** `adminDecision = 'approved'` when a human decided | `attendance/` exists; `attendance_decisions` row if human |
| `rejected` | `needsReview` retained **and** `adminDecision = 'rejected'` (the row was never server-confirmed attendance) | decision fields set; no `attendance/` |

`needs_review` is the storage string for the canonical `pending_review`. No `'pending_review'` literal exists today and none should be introduced locally — doing so would create a fifth status and break `fromStorage` (`offline_event.dart:55-70`).

### 4.3 Transition diagram

```mermaid
stateDiagram-v2
    state "pending_sync (local only)" as PS
    state "pending_review" as PR
    state "approved" as AP
    state "rejected" as RJ
    state "in-flight upload (local sub-state)" as UP
    state "expired (local terminal)" as EX

    [*] --> PS: offline capture (trusted or mocked)
    [*] --> PR: online attempt, platform reports mocked

    PS --> UP: flush starts
    UP --> PS: failed upload / timeout / callable error
    UP --> PS: app restarted mid-upload (crash recovery)
    UP --> AP: submitOfflineAttendance returns accepted (clean evidence)
    UP --> PR: submitOfflineAttendance returns pending_review
    PS --> EX: 7-day window elapsed before any upload

    PR --> PR: retry / duplicate is a no-op (same eventId)
    PR --> AP: decideAttendanceReview approved
    PR --> RJ: decideAttendanceReview rejected

    AP --> [*]
    RJ --> [*]
    EX --> [*]
```

Canonical names only. `UP` is the existing `'uploading'` sub-state, drawn for completeness; it is not a fifth canonical state. `PS` maps to local storage `'pending'`, `PR` maps to local `'needs_review'` plus `attendance_review_requests.status == 'pending'`, `AP` maps to local `'synced'` (or `'needs_review'` + `adminDecision = 'approved'` if the row has not been mirrored yet), and `RJ` maps to `'needs_review'` + `adminDecision = 'rejected'`. See §4.2 and D-34.

Rejection deliberately does **not** rewrite the local row to a rejected status, because the existing model states that a decision never changes what the server accepted (`offline_event.dart:73-80`); it records a verdict instead.

### 4.4 Transition ownership table

Every transition has exactly one owner. No transition has two.

| From | To | Trigger | Owner | Idempotency |
| --- | --- | --- | --- | --- |
| — | `pending_sync` | Offline capture completes | Client (SQLite transaction) | `eventId` unique index |
| — | `pending_review` | Online mock attempt submitted | `attendanceCheckIn` / `attendanceCheckOut` | `clientEventId` per uid |
| `pending_sync` | `uploading` | Flush picks the row | Client | batch cap 20 / attempts 10 |
| `uploading` | `pending_sync` | Upload failed / timeout / network loss | Client | `attempts++`, `lastError` set |
| `uploading` | `synced` | Server returned `accepted` | `submitOfflineAttendance` | `eventId` |
| `uploading` | `needs_review` | Server returned `pending_review` | `submitOfflineAttendance` | `eventId` |
| `pending_sync` | `expired` | Window elapsed with no successful upload | Client (local policy) + D-32 | terminal |
| `pending_review` | `approved` | Authorised decision | `decideAttendanceReview` | request status + `eventId` |
| `pending_review` | `rejected` | Authorised decision | `decideAttendanceReview` | request status + `eventId` |
| `needs_review` | `synced` | Decision observed as approved | Client mirror of `decideAttendanceReview` | `adminDecision` one-way (`offline_event.dart:568-573`) |

`getAttendancePolicy` owns **no** transition. It returns the policy version used to interpret a transition, including whether mock handling is `review` or `block` so the behaviour can be reverted without a client release.

### 4.5 Edge-case behaviour

#### Retry

- Retry is a re-submission of the same `eventId` / `clientEventId`. It is not a new attempt.
- Server behaviour is the base report's decision table (§19.2): same key + same payload → `already<Outcome>`, no write. Same key + different payload → `conflict`.
- Client keeps its local copy of the decision table as a **pre-check only**, never as authority (base report §14.4).
- Retry never changes `deviceEventTimeMs`, `dayBucket`, `serverDocId`, `eventId`, `siteCacheStale`, or any trust field.

#### Duplicate submission

- The incident id is **deterministic**: `incidentId = 'inc_' + eventId` (or an equivalent server-side deterministic derivation). A replay therefore converges on the same document instead of minting a second incident.
- A duplicate submission must not create a second review request and must not create a second incident.
- A duplicate must never flip `approved` back to `pending_review`, and never downgrade a decision.

#### App restart

- `pending_sync` rows survive restart because they are in SQLite, not memory.
- Rows left in `uploading` when the process died are reset to `pending` on startup (existing crash-recovery posture, `offline_event.dart:27-32`).
- The trust columns must survive the reset untouched. They are evidence, not transient state.
- An online mock attempt has no local row today. If the employee closes the app, the attempt is only discoverable through `attendance_review_requests` by a known `eventId`, which the client may no longer hold. D-33 (OPEN) records the recommendation to persist a lightweight receipt for online attempts.

#### Expired queue

See §3.5. Two properties are non-negotiable regardless of which option is chosen:

1. No silent deletion (AR-08).
2. No `approved` outcome for an event outside the 7-day window (policy unchanged).

#### Failed upload

| Failure | Local result | Evidence |
| --- | --- | --- |
| Network loss | `uploading → pending`, `attempts++` | intact |
| Callable timeout / cold start | same | intact |
| `unauthenticated` | same; sign-in prompted | intact |
| `permission-denied` | same; surfaced as a generic sync error, not a mock disclosure | intact |
| `conflict` | `needsReview` with a conflict reason; surfaced to support with the event id | intact |
| `expired_evidence` | terminal per D-32 | intact |

A failed upload of a **mock** event must not be retried in a way that hides it, and must not be dropped from the queue because it "cannot succeed". If the server would reject it, the server rejects it; the client does not pre-emptively discard.

### 4.6 Invariants the implementation must preserve

1. `pending_sync` never appears in Firestore.
2. Upload success ≠ approval.
3. No state transition is driven by the client's own verdict alone.
4. `adminDecision` is one-way: `null → approved | rejected`, never back (existing, `offline_event.dart:73-80`).
5. A rejected event retains its row and its evidence.
6. Every transition that reaches `approved` has a server-side artefact proving it.
7. `checkInVerified` / `checkOutVerified` are never touched by any state transition.

---

## 5. Data and evidence model

### 5.1 Evidence classes

This distinction is the backbone of §8. It must appear in code comments and in the admin UI.

| Class | Definition | Examples | Trust |
| --- | --- | --- | --- |
| **A — client claim** | Produced by the employee's device before or during submission. Unauthenticated beyond "this uid sent it". | coordinates, accuracy, `deviceEventTime`, `deviceId`, `locationTrustStatus`, platform string, OS version, app version, photo bytes, `clientClaimedDistanceMeters` | **Never authoritative.** A claim is not evidence of truth. Adverse claims are believed against the employee; favourable claims are not. |
| **B — server-derived at receipt** | Computed or stamped by the trusted process. | `request.time`, verified uid, token claims, App Check verdict (if enabled), payload shape/range validation, recomputed distance from submitted coordinates, recomputed verdict, policy version | Authoritative for *what was received*, not for *what happened on site*. |
| **C — server-authoritative outcome** | The decision and its audit. | `attendance/` document, `attendance_decisions` row, decision actor, `decidedAt`, payroll eligibility | Authoritative. |

**Explicit statement:** class A evidence is **not tamper-proof**. Nothing in this design makes it tamper-proof. A modified client or a rooted device can alter every byte of class A before it is submitted. The design's claim is narrower and honest: class A is *preserved unmodified by the app*, *attributed to a uid*, *never allowed to self-approve*, and *always subject to class B validation and, where suspicious, class C decision*.

### 5.2 Local schema additions (additive only)

`offline_events` (existing table, `offline_database.dart`) gains columns. All are nullable or defaulted so existing rows migrate cleanly.

| Column | Type | Nullable | Purpose | Notes |
| --- | --- | --- | --- | --- |
| `locationTrustStatus` | TEXT | yes (`NULL` = unknown) | `'trusted'` / `'mocked'` / `'signal_unavailable'` / `'invalid'` | Mirrors `LocationTrustStatus` (`location_trust.dart:12-30`). `NULL` for rows captured before the migration; must render as "not recorded", never as `trusted`. |
| `trustSignalSource` | TEXT | yes | e.g. `'platform_mock_flag'` | Free vocabulary, server-validated against an allowlist. |
| `trustSignalPlatform` | TEXT | yes | `'android'` / `'ios'` / `'web'` / `'windows'` / `'macos'` / `'linux'` | Claim. |
| `trustCapturedAtMs` | INTEGER | yes | When the verdict was produced | Distinct from `deviceEventTimeMs`, which is the attendance instant. |
| `osVersion` | TEXT | yes | Admin triage only; retention-gated | Optional; data minimisation applies. |
| `appVersion` | TEXT | yes | Detects pre-change clients | Required for the version-gate decision (D-08). |

Consequences that must be handled at implementation time:

- `OfflineEvent.toMap()` / `fromMap()` (`:413-486`) and `copyWith` (`:512-557`) change.
- The existing unit test that asserts the exact `toMap` key set will fail. That is expected and correct: the test guards "no secrets", and the new keys are not secrets. The test must be updated to assert the *new* exact set, not loosened.
- The migration must be forward-only and idempotent, in the same style as the existing schema.
- `OfflineEventStatus` does **not** gain a value. `needsReview` is reused for `pending_review`.

### 5.3 `attendance_review_requests/{eventId}` — unchanged shape, constrained content

The document keeps its existing 17 keys (`firestore.rules:739-745`). No new key is added, for two reasons:

1. **`reviewCreateKeys()` is a strict `hasOnly` allowlist** (`:739-745`, `:756`). Adding a key is a rules change, and rules changes are gated (base report §17).
2. **The owner can read their own request.** `allow get: if isAdmin() || resource.data.ownerUid == requesterUid()` (`firestore.rules:878`). Any mock-specific text placed in `reviewReason` would therefore be readable by the employee's own client. That directly violates AR-13/AR-17.

Therefore:

| Field | Constraint |
| --- | --- |
| `reviewReason` | Uses the existing generic vocabulary. **Must not** contain `mock`, `spoof`, `fake GPS`, `rooted`, or the incident type. Recommended generic value: `'location_requires_review'`. |
| `status` | `'pending'` at creation, pinned by rules (`:787`). |
| `requestedAt` | Server-stamped (`:788`). |
| evidence keys | Immutable after create; no update path for the owner. |

Where the *specific* reason is needed, the incident carries it and the admin UI joins on `eventId`.

### 5.4 `attendance_security_incidents/{incidentId}` — new collection

Write path: **server only** (Admin SDK). Client has no create, update, or delete. Read path: admin only.

| Field | Type | Source class | Purpose |
| --- | --- | --- | --- |
| `incidentId` | string | C | Deterministic: derived from `eventId` so replays converge |
| `incidentType` | string | C | Exactly `'mock_location_detected'` for this flow. Reserved for future types. |
| `severity` | string | C | `'medium'` recommended for mock (a signal, not a proven act) |
| `ownerUid` | string | B | Verified uid |
| `ownerNameSnapshot` | string | B | From the user document at decision time |
| `departmentSnapshot` | string | B | From the user document at decision time |
| `kind` | string | A/B | `'in'` / `'out'`; validated |
| `origin` | string | B | `'online'` / `'offline'`; server-set from the callable used, not from the client |
| `eventId` | string | A/B | Link to the review request; immutable |
| `serverDocId` | string | A/B | The attendance document id the event would target |
| `attemptDeviceEventTime` | timestamp | A | Client-claimed attendance instant |
| `serverReceivedAt` | timestamp | B | `request.time` |
| `syncDelaySeconds` | number | B | `serverReceivedAt - attemptDeviceEventTime`; computed, useful for triage |
| `platform` | string | A | Client-claimed platform |
| `signalSource` | string | A | Client-claimed signal source |
| `signalValue` | string | A | `'mocked'` / `'signal_unavailable'` / `'invalid'` |
| `latitude`, `longitude` | number | A | Submitted coordinates |
| `accuracyMeters` | number \| null | A | **Nullable.** Absent stays absent. |
| `deviceId` | string | A | Existing opaque device reference; never a raw secret |
| `appVersion`, `osVersion` | string \| null | A | Triage |
| `policyVersion` | string | B | Which rules produced the verdict |
| `state` | string | C | `'open'` → `'reviewed'` only |
| `decisionId` | string \| null | C | Set in the same transaction as the decision |
| `decisionOutcome` | string \| null | C | `'approved'` / `'rejected'` |
| `createdAt` | timestamp | B | `request.time` |
| `updatedAt` | timestamp | B | `request.time` on the only allowed update |

Design constraints:

- **No free-text note from the client.** Only the admin's `decisionNote` (≤ 200 chars) appears, on the decision, not on the incident.
- **No photo copy.** The photo stays where the review request points (`photoUrl`). Duplicating it doubles the privacy surface for no decision value.
- **No intent field.** There is deliberately no `malicious: true`. AR-06 forbids it. The UI wording is fixed in §7.2.
- **Append-only in practice.** The only permitted mutation is `state` / `decisionId` / `decisionOutcome` / `updatedAt`, written once inside the decision transaction. No delete. Rules: `allow read: if isAdmin(); allow write: if false;`.

### 5.5 `attendance_decisions/{decisionId}` — one addition

The existing append-only row (base report §21.1) gains `incidentId` so the audit chain closes: attempt → incident → decision → attendance. Nothing else changes.

### 5.6 Data minimisation and retention

Per the privacy-by-design skill (purpose limitation, minimisation, storage limitation):

| Data | Purpose | Retention |
| --- | --- | --- |
| Coordinates (attempt and attendance) | Geofence decision, payroll dispute | With the attendance record (D-21 OPEN) |
| Accuracy | Verdict plausibility | Same as coordinates |
| `signalValue`, `signalSource`, `platform` | Triage of a technical signal | With the incident; bounded (D-35 OPEN) |
| `deviceId` | Binding and repeat-signal detection | With the incident; subject to D-21 |
| `osVersion`, `appVersion` | Detect suppressed signals | Short (e.g. 90 d) — recommended |
| `syncDelaySeconds` | Distinguish device-time manipulation | Derived; recomputable, so not necessarily stored |
| Photo | Review evidence | Pending + bounded period (D-21) |
| Coordinates in logs | **Never.** Not in client logs, not in Cloud Logging payloads. | n/a |

The incident collection is a **security** record, not a personnel file. It must not become a de-facto attendance history. Retention of incidents is therefore expected to be **shorter** than attendance retention, not longer — an inversion that is easy to get wrong and worth stating explicitly.

---

## 6. Callable ownership and trust boundaries

Written against Option A (five 2nd-gen HTTPS callables). Option A is **not approved** (D-10 OPEN); this table is the contract to implement if it is.

### 6.1 Ownership matrix

| Callable | Owns | May write | May never write |
| --- | --- | --- | --- |
| `attendanceCheckIn` | Online check-in evaluation; mock routing; review-request + incident creation | `attendance/` (clean only), `attendance_review_requests/`, `attendance_security_incidents/` | `checkInVerified`, any decision field, any payroll field |
| `attendanceCheckOut` | Online check-out evaluation; mock routing; review-request + incident creation | `attendance/` checkout fields (clean only), review request, incident | `checkInVerified` / `checkOutVerified`, decision fields |
| `submitOfflineAttendance` | Offline ingestion, per-event verdict, evidence preservation | `attendance/` (clean only), review request, incident | decisions, any client-supplied verdict |
| `decideAttendanceReview` | The only path to `approved` / `rejected` | request decision fields, `attendance/` (apply), `attendance_decisions/`, incident `state`/`decisionId` | the request's evidence fields |
| `getAttendancePolicy` | Policy/version read | nothing | everything |

**No other component may move a state.** The client mirrors; it does not decide. Rules never decide; they validate or deny.

### 6.2 Trust boundary rules

1. **Client proposes, server disposes.** Every class-A field is a proposal.
2. **Adverse claims bind; favourable claims do not.** If the client says `mocked`, the server must treat the event as suspicious. If the client says `trusted`, the server gains nothing. This asymmetry is deliberate and must be implemented exactly that way.
3. **The server never accepts a client-supplied distance, verdict, site resolution, status, receipt time, actor name, or decision.**
4. **`request.time` is the only clock.** `requestedAt`, `serverReceivedAt`, `decidedAt`, `createdAt` are server values (`firestore.rules:788`, `:826`).
5. **Authorise before acting.** Role, active status, ownership, and (if D-22 is approved) non-self-approval are checked before any read of evidence or any write.
6. **No PII in logs or error messages.** Errors are codes (`failed-precondition`, `permission-denied`, `already-exists`, `conflict`) not coordinates.
7. **Admin SDK bypasses rules.** Therefore incident integrity depends on the callable's code plus GCP audit logging, not on `firestore.rules`. This must not be misrepresented as a rules-enforced control.

### 6.3 Ordering constraints this addendum adds

| # | Constraint | Why |
| --- | --- | --- |
| **A-1** | The incident collection's admin-read rule must exist **before** the admin UI ships, otherwise the queue renders empty. | A missing match block denies reads. |
| **A-2** | `reviewCreateKeys()` must **not** gain a mock field. The generic `reviewReason` vocabulary must ship with the client change. | `hasOnly` (`:739-745`) plus owner-readable requests (`:878`) → disclosure. |
| **A-3** | The local trust columns must land **before** the capture path stops throwing, otherwise the first mocked event is persisted with `NULL` signal and is indistinguishable from a legacy row. | AR-08 |
| **A-4** | `submitOfflineAttendance` must be able to return `pending_review` **before** the client stops writing offline events directly, otherwise the client has nowhere to put the outcome. | Base report §17 R-6 |
| **A-5** | `decideAttendanceReview` must exist **before** the incident can be closed, otherwise incidents accumulate as permanently `open`. | AR-23 |
| **A-6** | `R-0` still precedes any server-owned attendance field. This addendum adds none, so `R-0` is unaffected — but must not be skipped for the incident's sake. | G-01 |

### 6.4 What rules must still do after this change

Unchanged from base report §17.4, and specifically:

- `attendanceCreateOk` / `attendanceOfflineCreateOk` keep their `hasOnly` allowlists (`R-0`).
- The 5-minute-past / 2-minute-future skew guard, the 7-day / +2-minute offline window, and day-bucket pinning remain.
- The review request stays create-only, owner-only, evidence-immutable, one-way-decided, no-delete (`:735-893`).
- `attendance_review_requests` remains owner-`get`-only, admin-`list` (`:878-881`).
- Nothing about `checkInVerified` / `checkOutVerified` changes.

---

## 7. Employee and admin UX

### 7.1 Employee copy

The constraint is a narrow corridor: do not disclose the mechanism, do not falsely claim success. Both failures are real. A red "mock location detected" banner is a mechanism disclosure and an accusation. "Attendance successful" is a lie.

| Situation | Required copy (English) | Required copy (Arabic) | Prohibited |
| --- | --- | --- | --- |
| Offline capture, saved | "Saved on this device — waiting for synchronization." | «تم الحفظ على هذا الجهاز — بانتظار المزامنة.» | "Recorded", "Successful", any checkmark implying acceptance |
| Offline capture, mock signal present | **Identical to the row above.** No variant. | identical | Any hint that this attempt is different |
| Online submit, mock signal present | "Submitted — pending confirmation." | «تم الإرسال — بانتظار التأكيد.» | "Attendance successful", "Rejected", "GPS problem" |
| Synced and accepted | "Recorded." | «تم التسجيل.» | — |
| Under review (server-confirmed `pending_review`) | "Submitted — pending confirmation." | «تم الإرسال — بانتظار التأكيد.» | "Under investigation", "Suspicious" |
| Approved after review | "Recorded." | «تم التسجيل.» | "Approved" (internal vocabulary) |
| Rejected after review | "Not recorded. Contact your administrator." | «لم يتم التسجيل. تواصل مع المسؤول.» | The reason, the signal, the detector |
| Upload failed | "Saved on this device — will retry." | «تم الحفظ على هذا الجهاز — ستتم إعادة المحاولة.» | Any error code containing `mock` |

Rules for the whole surface:

- **One vocabulary for pending.** The employee must not be able to distinguish "pending because offline" from "pending because reviewed" by wording alone. Both say pending confirmation. This is intentional: the distinction is a security detail (AR-17) and also an inference channel (T-11 in §8).
- **No mechanism nouns.** The employee UI must not contain the strings `mock`, `spoof`, `fake`, `root`, `emulator`, `simulat`, `detected`, `integrity`, `Play Integrity`, `App Check`, or the incident type, in any language.
- **No red.** Use the neutral/amber pending treatment already used for sync states. A dedicated error surface is reserved for genuine local failures (storage full, permission denied), not for trust verdicts.
- **Bilingual.** Both ARB files exist (`lib/l10n/app_ar.arb`, `lib/l10n/app_en.arb`). New keys must be added to both, and the copy deck requires owner sign-off (D-36 OPEN).
- **Support script.** Frontline staff need an answer to "why does it say pending?". The script must not disclose the mechanism either. This is an owner/ops deliverable, not an engineering one.

### 7.2 Admin evidence surface

The admin panel is the only place the technical signal appears. Required fields, in the order they should appear:

| Group | Field | Rule |
| --- | --- | --- |
| Identity | Employee name, employee id, department, uid | Snapshot; never a live join that can be edited away |
| Attempt | Kind (check-in / check-out) | — |
| Attempt | **Original attempt time** (`attemptDeviceEventTime`) | Labelled "Device-recorded time (claim)" |
| Attempt | **Received / sync time** (`serverReceivedAt`) | Labelled "Received by server" |
| Signal | `signalValue` and `signalSource`, platform | Rendered as: "Technical signal: the device's platform reported this location as mocked." |
| Signal | Explicit disclaimer | "This is a technical signal, not proof of intent." (AR-06) |
| Location | Latitude, longitude | Monospace, full precision as stored |
| Location | Accuracy | If `null`: "Accuracy not reported." Never a default. |
| Location | Recomputed distance to site | Class B; labelled "Server-computed" |
| Device | `deviceId`, `appVersion`, `osVersion` | Subject to D-21/D-35 retention |
| Link | Linked attempt (`eventId`, `serverDocId`) and link to the review request | Both directions navigable |
| Incident | `incidentId`, `incidentType`, `state`, `createdAt` | Read-only |
| Decision | Outcome, actor, `decidedAt`, note | Append-only history, not a form |
| Audit | `decisionId` and the `attendance_decisions` entry | Visible, immutable |

Admin UI prohibitions:

- **No editing of incident fields.** No "clear incident", no "dismiss without decision". The only closure is a decision.
- **No deletion.** Not of the incident, not of the request, not of the decision.
- **No invented evidence.** Missing accuracy, missing coordinates, or a missing signal are rendered as missing with an explicit label.
- **No conflating the two clocks.** Never show a single "time" field. Device-claimed time and server-received time are different facts and the distinction is often the entire evidentiary value.
- **No "GPS spoofing" headline.** The incident type is internal; the header is "Location requires review".
- **No self-review affordance** if D-22 is approved. If it is not approved, the UI still must not encourage it.

### 7.3 Empty and degraded states

| State | Rendering |
| --- | --- |
| Incident open, request pending | "Awaiting decision" + decision controls |
| Request decided, incident open (should not happen) | "Data inconsistency — do not decide" + support reference. This indicates a failure of the atomic closure in §6.1 and must be alerted, not silently repaired. |
| Request missing, incident present | "Attempt record missing" — still no delete affordance |
| `signalValue = 'signal_unavailable'` | No incident is expected. If one exists, treat as inconsistent. |

The inconsistency rows matter: the whole design depends on the decision transaction closing the incident at the same instant. A visible inconsistency is a bug signal, not a workflow state to paper over.

---

## 8. Security threat analysis and residual risks

Method: attack-tree decomposition (root goal → AND/OR sub-goals → leaves with cost / skill / time / detectability), applied to the ten scenarios the owner requires, plus two derived threats that the approved UX creates. Every control is labelled with whether it is class A, B, or C evidence (§5.1).

**The honest headline:** this change makes mock-GPS attempts *visible and reviewable*. It does **not** make them *preventable*. Before, a mocked attempt was silent and unrecorded; now it is silent to the employee but recorded for the admin. A determined attacker with a modified client still wins, and no client-side change alters that.

### 8.0 Root attack tree

```text
GOAL: obtain countable, payroll-eligible attendance without being on site
│
├── OR ── 1. defeat position validation
│         ├── 1a. mock the OS location provider            [T-1, T-8]
│         ├── 1b. submit forged coordinates to the server  [T-6]
│         ├── 1c. replay a colleague's valid payload       [T-6]
│         └── 1d. collude with someone on site             [residual]
│
├── OR ── 2. defeat the suspicious-attendance flow
│         ├── 2a. suppress the mock signal                 [T-7, T-8, T-12]
│         ├── 2b. tamper with the local queue              [T-1]
│         ├── 2c. delete or destroy evidence               [T-2, T-5]
│         └── 2d. force a duplicate that confuses triage   [T-3]
│
├── OR ── 3. defeat the review
│         ├── 3a. self-approve                             [T-9]
│         ├── 3b. collude with an admin                    [residual]
│         └── 3c. erase the incident after the fact        [T-10]
│
└── OR ── 4. defeat the time model
          ├── 4a. move the device clock                    [T-4]
          └── 4b. wait out the window and resubmit         [T-4, expired path]
```

### 8.1 The ten required scenarios

---

#### T-1 — Local queue tampering

```text
GOAL: make a mocked or out-of-range event look clean
│
└── AND ── modify the SQLite row AND have it accepted
          ├── gain write access to the app's private DB        [cost: low on rooted, high otherwise]
          ├── set locationTrustStatus = 'trusted'              [trivial]
          ├── replace latitude/longitude with in-radius values [needs a valid site]
          └── submit before the 7-day window closes            [trivial]
```

| Attribute | Value |
| --- | --- |
| Cost | Low (rooted / debuggable build). High otherwise. |
| Skill | Low–medium |
| Time | Minutes |
| Detectability | **Low** — the server sees a well-formed event with plausible coordinates |

**Controls now:** `eventId` immutability; shape/range/window checks; server-side distance recomputation (which recomputes *from the tampered coordinates*, so it does not help); device binding; review of any event with a suspicious signal (which tampering removes).

**Residual: HIGH.** Migitating options, neither approved: a local integrity envelope (HMAC over the row using a Keystore-held key) raises the cost and converts silent tampering into detectable tampering — but it is defeated on a rooted device and is *tamper-evidence*, not tamper-proofing (D-31 OPEN). The only real fix is independent evidence at capture time (WP-04 QR bound to the event).

---

#### T-2 — Evidence deletion or edit

```text
GOAL: remove the trace of a suspicious attempt
│
└── OR ── 1. delete the SQLite row before upload
    ├── 2. delete the local photo file
    ├── 3. edit the row's fields
    └── 4. clear app data entirely                        [see T-5]
```

| Attribute | Value |
| --- | --- |
| Cost | Low (rooted / app data access) |
| Skill | Low |
| Time | Minutes |
| Detectability | **Low** locally; **none** server-side if the event never arrives |

**Controls now:** `discardEvent` refuses rows with `adminDecision != null`; the app never deletes a decided row; the server only ever sees what arrives.

**Residual: HIGH for pre-upload deletion.** Nothing on the device can prevent the owner of the device from deleting local data. The only partial mitigation is to **upload suspicious events first** (priority queue) so the exposure window is as short as connectivity allows. That prioritisation is a recommendation, not approved behaviour, and does not change the residual.

---

#### T-3 — Duplicate upload

```text
GOAL: create two countable records, or make the queue ambiguous
│
└── AND ── replay the same event AND have it applied twice
          ├── resend the same eventId                        [blocked]
          └── resend with a fresh eventId                    [a new attempt, not a duplicate]
```

| Attribute | Value |
| --- | --- |
| Cost | Low |
| Skill | Low |
| Time | Seconds |
| Detectability | **High** — deterministic ids converge |

**Controls:** `eventId` as the idempotency key; the base report's decision table (§19.2); deterministic `incidentId`; the transaction is the unit of write; `alreadyAccepted` / `conflict` outcomes.

**Residual: LOW.** The remaining risk is triage confusion, not double payment. A second *different* event is a second attempt and is handled as such.

---

#### T-4 — Device time change

```text
GOAL: place an event at a time that helps
│
└── AND ── change the clock BEFORE capture AND pass the window checks
          ├── set the clock so dayBucket = a desired day
          ├── set deviceEventTime inside the 7-day window
          └── avoid exceeding the +2-minute future tolerance
```

| Attribute | Value |
| --- | --- |
| Cost | None |
| Skill | None |
| Time | Seconds |
| Detectability | **Medium** — `syncDelaySeconds` and event ordering expose implausible sequences |

**Controls:** `deviceEventTimeMs`, `dayBucket`, and `serverDocId` are frozen at capture (`offline_event.dart:108-124`); the 7-day / +2-minute window (`firestore.rules:321-325`); `reviewEventTimeOk` 216 h / +5 min (`:808-813`); server receipt time is independent; the checkout-before-checkin sequence is refused.

**Residual: MEDIUM.** A clock moved *before* capture produces a coherent-looking event. Only the delta between device time and receipt time, and cross-event sequencing, give it away — and both are signals for review, not proofs.

---

#### T-5 — App data clear or reinstall

```text
GOAL: destroy pending suspicious evidence and reset identity
│
└── AND ── clear storage AND keep using the account
          ├── remove all pending_sync rows
          ├── remove the device binding
          └── reappear with a new deviceId                     [rebinding path]
```

| Attribute | Value |
| --- | --- |
| Cost | None |
| Skill | None |
| Time | Minutes |
| Detectability | **Medium** — binding history and rebinding audit |

**Controls:** nothing prevents the clear. Pending events are lost; the server never learns they existed. Rebinding is audited by the existing binding flow.

**Residual: MEDIUM.** Consequence is *loss of evidence*, not *gain of attendance*. That asymmetry limits the damage and should be stated to the owner explicitly: reinstall is a denial-of-accountability attack, not an acceptance attack. The recommended mitigation is the same as T-2: upload suspicious events first, and record the last successful sync on the server so an unexplained gap is visible.

---

#### T-6 — Forged offline payload

```text
GOAL: submit a hand-crafted event that was never captured
│
└── AND ── reach the write path AND satisfy every server check
          ├── authenticate as a real bound employee
          ├── produce a shape-valid payload                     [easy: shapes are public]
          ├── put coordinates inside a real site radius         [easy]
          ├── produce a deviceEventTime inside the window       [easy]
          └── claim signalValue = 'trusted'                     [easy]
```

| Attribute | Value |
| --- | --- |
| Cost | None |
| Skill | Low |
| Time | Minutes |
| Detectability | **Low** — this is indistinguishable from a genuine clean offline event |

**Controls:** auth + active + bound; `hasOnly` key allowlists (`R-0`); ownership binding; day/time windows; `reviewCreateOk` shape checks; the callable's shape validation. App Check (D-16) and a minimum client version (D-08) raise the cost but are not deployed and are not controls in themselves.

**Residual: HIGH, and unchanged by this addendum.** The base report already states that an offline event carries no independently verifiable evidence (phase-0 F-07, base §14.3). A forged clean payload is byte-identical to a forged mocked payload with the flag flipped. Nothing in the mock-review flow addresses it; only independent evidence (WP-04 QR, WP-05 attestation) does.

---

#### T-7 — False "mock detection unavailable"

```text
GOAL: avoid the incident by claiming the platform cannot report mock
│
└── AND ── claim signal_unavailable AND not be contradicted
          ├── claim platform = web  or  iOS < 15
          ├── omit the platform mock flag
          └── pass every other check
```

| Attribute | Value |
| --- | --- |
| Cost | None |
| Skill | Low |
| Time | Seconds |
| Detectability | **Very low on web; medium on Android** |

**Controls:** the server records the claimed platform and app version; `signal_unavailable` is treated as **not trusted** but per WP-01 it is also **not** evidence of spoofing, so the event proceeds with a record. On Android, a genuine client always supplies a flag, so a missing flag is anomalous — but the server cannot prove the client is genuine.

**Residual: HIGH on web/PWA, MEDIUM on Android.** The Web platform genuinely cannot report mock location (`location_trust.dart` platform capability: Android only; Web and iOS < 15 report `signalUnavailable`). A legitimate PWA user and a lying native client produce the same payload. **This addendum must not be represented as solving the PWA case.** The only structural answer is to stop treating the PWA as an attendance-capable client, or to require independent evidence there — both are owner decisions, not engineering ones.

---

#### T-8 — Rooted or modified client

```text
GOAL: run a client that reports whatever is convenient
│
└── AND ── replace or patch the trust evaluator AND remain convincing
          ├── hook LocationTrustEvaluator → always 'trusted'
          ├── generate a UID-valid token
          └── replay plausible coordinates
```

| Attribute | Value |
| --- | --- |
| Cost | Low with a rooted device and a repackaged APK |
| Skill | Medium |
| Time | Hours |
| Detectability | **Low** |

**Controls:** none in-app. App Check / Play Integrity would attest that *some* genuine app build is running, not that the location is real, and is not enabled (D-16 OPEN, U-03 unknown).

**Residual: HIGH.** This is the base report's G-02 and it survives intact. Any design that says "the client reports a mock signal" is a design that a modified client can lie about. The mitigation is architectural (server-side geofence reduces the value of a *fake* location only when combined with independent evidence like a QR scan), not client-side.

---

#### T-9 — Self-approval

```text
GOAL: approve your own suspicious attempt
│
└── AND ── be an active admin AND be the owner of the event
          ├── open the review queue
          ├── approve the request
          └── have the attendance applied in the same transaction
```

| Attribute | Value |
| --- | --- |
| Cost | None |
| Skill | None |
| Time | Seconds |
| Detectability | **High in the audit trail, if anyone looks** |

**Controls:** today the client transaction permits it — the only check is `isAdmin()` (base report §13.3, "Self-approval possible: **yes**"). `D-22` recommends a ban (`auth.uid != ownerUid`) and is **OPEN**.

**Residual: HIGH until D-22 is approved; MEDIUM afterwards** (a second colluding admin remains, and that is irreducible in a two-admin organisation). This addendum does not approve D-22 and must not be read as doing so.

---

#### T-10 — Admin alters or erases the incident without audit

```text
GOAL: make a suspicious event disappear
│
└── OR ── 1. delete the incident document
    ├── 2. edit its fields to look benign
    ├── 3. delete the review request
    └── 4. edit Firestore outside the app (console / Admin SDK / a script)
```

| Attribute | Value |
| --- | --- |
| Cost | None for an app-level admin; low for a console operator |
| Skill | None |
| Time | Seconds |
| Detectability | **App-level: high (rules deny). Console/Admin SDK: only via GCP audit logs.** |

**Controls:** `allow write: if false` on the incident for clients; no delete path anywhere in the app; `attendance_decisions` is append-only and holds the decision; the decision transaction closes the incident in the same commit — so a decided-but-open incident is a detectable inconsistency.

**Residual: MEDIUM.** Rules do not bind the Admin SDK or the console. Real protection requires Cloud Audit Logs on Firestore, retention on those logs, and separation of duties between the person who can run console edits and the person who reviews attendance. **None of that exists today and none of it is in scope here.** The honest position: the app prevents accidental and casual erasure; it does not prevent a determined operator.

---

### 8.2 Two derived threats created by the approved UX

#### T-11 — Status-oracle inference

The employee sees exactly two pending messages ("Saved on this device…" and "Submitted — pending confirmation."). The second appears for *both* a normal server-side review and a mock incident. Nevertheless, an attentive employee can infer that a review was triggered when a normally instant check-in becomes pending. The signal is weak, delayed, and non-specific, but it exists.

- Residual: **LOW–MEDIUM.** Accepted, because the alternative (a different message for a mock event) is a direct mechanism disclosure and a worse violation of AR-13.
- Mitigation: keep the wording identical across review causes, and never expose an incident id, reason code, or timing that distinguishes causes.
- One residual inference remains unavoidable: if clean online check-ins are instant and this one is not, the employee learns *something*. Do not pretend otherwise in the owner report.

#### T-12 — Incident suppression by omission

Every control in T-7 and T-8 reduces to the same primitive: the incident only exists if the client says so. A client that silently reports `trusted` produces no incident and no review.

- Residual: **HIGH**, and identical to T-8. Restating it separately matters because it is easy to read §2 and conclude that "mock attempts now create incidents" means "mock attempts are now caught". They are caught *when the client reports them*. This must be stated in the owner-facing summary without hedging.

### 8.3 Residual risk register

| ID | Risk | Before this addendum | After | Status |
| --- | --- | --- | --- | --- |
| T-1 | Local queue tampering | Unrecorded, undetected | Unrecorded, undetected | **Unchanged** |
| T-2 | Evidence deletion | Unrecorded | Unrecorded | **Unchanged** (narrower window if priority upload ships) |
| T-3 | Duplicate upload | Possible | Bounded by idempotency | **Improved** |
| T-4 | Device time change | Partly bounded | Partly bounded + review signal | **Slightly improved** |
| T-5 | App data clear | Unrecorded | Unrecorded | **Unchanged** |
| T-6 | Forged offline payload | Possible | Possible | **Unchanged** |
| T-7 | False "signal unavailable" | N/A (no flow) | Possible | **New exposure, documented** |
| T-8 | Rooted/modified client | Possible | Possible | **Unchanged** |
| T-9 | Self-approval | Possible | Possible until D-22 | **Unchanged** |
| T-10 | Admin erasure | Possible | Bounded at app level, not at console | **Improved, not solved** |
| T-11 | Status oracle | N/A | Weak inference | **New, accepted** |
| T-12 | Incident suppression | N/A | Possible | **New, documented** |

**What this addendum genuinely improves:** visibility. A mock attempt that is *reported by the client* now produces a permanent, linked, reviewable record instead of a silent exception. That is a real gain for accountability and a real (if partial) deterrent. It is not a security control against a modified client.

**What it does not improve:** the ability to detect a mock that the client chooses not to report. Nothing client-side can fix that, and this document must not be summarised as if it could.

---

## 9. Acceptance criteria and test matrix

No tests are written in this task. This is the matrix to implement later, using the existing test conventions in `test/attendance/`.

### 9.1 Acceptance criteria

| ID | Given / When / Then |
| --- | --- |
| **AC-01** | Given an online check-in with a mocked fix, when submitted, then **no** `attendance/` document exists, one review request exists with `status='pending'`, and one incident exists with `incidentType='mock_location_detected'` and `eventId` equal to the request id. |
| **AC-02** | Given the same attempt, when the employee looks at the screen, then no string in any language contains `mock`, `spoof`, `fake`, `rooted`, `emulator`, `detect`, or the incident type, and the status is "Submitted — pending confirmation." |
| **AC-03** | Given a mocked fix while offline, when the employee submits, then one SQLite row exists with `status='pending'` and `locationTrustStatus='mocked'`, and the coordinates/accuracy/device time equal the captured values byte-for-byte. |
| **AC-04** | Given that row, when the app is force-killed and relaunched, then the row still exists with the same trust fields and is not marked `synced`. |
| **AC-05** | Given that row, when connectivity returns and the flush runs, then the server returns `pending_review`, the local status becomes `needs_review`, and still **no** `attendance/` document exists. |
| **AC-06** | Given the same successful flush, when the admin opens the queue, then the incident is visible, linked, and shows both the device-recorded time and the server-received time as separate labelled values. |
| **AC-07** | Given a suspicious attempt, when the admin approves it, then exactly one `attendance/` document is created in the same transaction as the decision, the incident becomes `reviewed`, and `attendance_decisions` holds the decision. |
| **AC-08** | Given a suspicious attempt, when the admin rejects it, then no `attendance/` document is created or modified and the incident becomes `reviewed` with outcome `rejected`. |
| **AC-09** | Given an approved attempt, when payroll-facing reports read it, then it is countable; given a `pending_review` attempt, it is excluded (D-03). |
| **AC-10** | Given the same offline event flushed three times, then exactly one review request and one incident exist, and the second and third calls return `already...`, not a new document. |
| **AC-11** | Given an offline event whose flush fails, then it returns to `pending_sync` with `attempts` incremented and its trust fields unchanged. |
| **AC-12** | Given an event older than 7 days, then it never becomes countable and is never silently deleted (behaviour per D-32). |
| **AC-13** | Given any state, `checkInVerified` and `checkOutVerified` are `false`; no transition writes them. |
| **AC-14** | Given an incident, no client and no admin app path can update or delete it; only the decision transaction may close it. |
| **AC-15** | Given `locationTrustStatus = NULL` (legacy row), the admin UI renders "not recorded", never "trusted". |

### 9.2 Test matrix

Levels: **U** unit · **W** widget · **I** integration · **E** end-to-end (emulator/device) · **R** rules unit test · **C** callable test (functions emulator).

| # | Scenario | Level | Setup | Expected | Notes |
| --- | --- | --- | --- | --- | --- |
| 1 | Trust evaluator returns `mocked` online | U | Inject a `Position` with the mock flag | Capture layer returns an attempt payload, does **not** throw | Replaces the current throw tests at `offline_capture.dart:616-630` |
| 2 | Mocked online attempt writes nothing to attendance | C+I | Callable + emulator | 0 docs in `attendance/`, 1 request, 1 incident | Key regression guard |
| 3 | Employee copy contains no mechanism nouns | W | Pump the attendance tab with a pending state | `find.textContaining` for each banned word returns nothing | Run in both locales |
| 4 | Offline mocked capture persists trust fields | U+I | In-memory SQLite | Row has `mocked` + source + platform; coordinates unchanged | Guards AR-08 |
| 5 | Restart preserves pending_sync | I | Insert, `uploading`, reopen DB | Row is `pending`, trust fields intact | Crash recovery |
| 6 | Flush → pending_review, no auto-approve | C | Callable returns `pending_review` | Local `needs_review`, no attendance doc | AR-12 |
| 7 | Duplicate flush is idempotent | C | Same `eventId` ×3 | 1 request, 1 incident, `already...` | T-3 |
| 8 | Expired event disposition | C | `deviceEventTime` 8 days old | Never countable; not deleted | Per D-32 |
| 9 | Failed upload retains evidence | U | Throwing transport | `pending_sync`, `attempts+1`, fields unchanged | — |
| 10 | Approval creates attendance atomically | C | Pending request + open incident | Attendance + decision + incident closed in one commit | Use a transaction-failure injection to prove atomicity |
| 11 | Rejection creates nothing | C | Pending request | No attendance doc; request decided; incident closed | — |
| 12 | Incident is immutable to clients | R | Rules emulator | Client update/delete denied; admin read allowed; admin write denied | **Requires a rules-test harness not currently installed** |
| 13 | Owner cannot read incident | R | Rules emulator, owner token | Denied | AR-17 |
| 14 | Owner **can** read own review request, and it contains no mock vocabulary | R+I | Rules emulator + read the doc | Read succeeds; `reviewReason` is generic | Closes the disclosure channel at `:878` |
| 15 | Self-approval blocked (if D-22 approved) | C | Admin uid == owner uid | `permission-denied` | Do not merge until D-22 is decided |
| 16 | Admin UI renders missing accuracy explicitly | W | Incident with `accuracyMeters: null` | "Accuracy not reported." | AR-21 |
| 17 | Both timestamps rendered distinctly | W | Incident with both values | Two labelled fields, never merged | AR-19 |
| 18 | Legacy `NULL` trust renders "not recorded" | W | Row without the column | "Not recorded", not "trusted" | AC-15 |
| 19 | No mock vocabulary within 2 hops of an incident | C | Incident + request | Incident holds the detail; request holds only the generic reason | AR-13/AR-17 |
| 20 | `checkInVerified` never flips | U | Run every transition | Always `false` | D-01/D-04 binding |

### 9.3 Test-harness gaps (disclosed)

- **No Firestore Rules emulator/testing skill is installed.** I confirmed this: the only rules-related skill present is `odoo-security-rules`, which is unrelated. Rows 12–14 therefore require hand-written `@firebase/rules-unit-testing` suites. This is a real capability gap in the toolchain, not a documentation gap.
- **No biometrics / liveness / face-verification skill is installed.** Not needed here, since face verification is retired (D-12), but disclosed because the base report also disclosed it.
- **`flutter-expert` has no bundled `resources/` directory.** Its `SKILL.md` points at `resources/implementation-playbook.md`, which does not exist. The skill's inline guidance was used; no substitute was invented.
- E2E rows should follow the existing selector discipline (stable keys / `data-testid`-style widget keys, network interception at the boundary) rather than text matching, except where the text itself is the assertion (row 3), which is the one place text matching is correct.

---

## 10. Updated decision ledger

Rules applied: no ID is reused; no CLOSED decision is altered; approved-here is separated from still-open; unapproved architecture recommendations and ungranted implementation authorisations are listed separately.

### 10.1 Owner-approved in this addendum

| ID | Decision | State | Consequence |
| --- | --- | --- | --- |
| **D-25** | Online mock GPS no longer hard-blocks the submission. The attempt becomes untrusted, non-payroll-eligible, awaiting review, with a linked `mock_location_detected` incident. | **APPROVED (this addendum)** | Supersedes the WP-01 product behaviour "mocked = no record". Does **not** supersede the security verdict: the fix is still never trusted. |
| **D-26** | Offline events, including mocked ones, are persisted durably with the original signal and evidence; never silently discarded or sanitised; `pending_sync` until the server ingests them; `pending_review` when suspicious; never auto-approved by sync success. | **APPROVED (this addendum)** | Requires an additive local schema change and a capture-path change. Both are unimplemented. |
| **D-27** | Employee-facing copy is neutral and accurate: no mechanism disclosure, no false success, local storage distinguishable from server acceptance. | **APPROVED (this addendum)** | Constrains §7.1. Final bilingual copy deck still needs sign-off (D-36). |
| **D-28** | Admin evidence surface minimum fields and prohibitions (§7.2). | **APPROVED (this addendum)** | Constrains the admin UI. Retention of each field remains D-21/D-35. |
| **D-29** | Incident type is exactly `mock_location_detected`; the incident records a technical signal, never proof of intent; attempts and incidents are separately linked records. | **APPROVED (this addendum)** | Forbids any `malicious` field and any accusatory UI copy. |

### 10.2 Opened by this addendum — still OPEN

| ID | Decision | Recommended default | Why it cannot be inferred from D-25…D-29 | State |
| --- | --- | --- | --- | --- |
| **D-30** | Write shape for a suspicious online attempt: review-request-first (recommended) vs a `pending_review` attendance document. | Review-request-first, no `attendance/` write | Affects reports, same-day collision, and legacy readers. Not settled by "do not hard-block". | **OPEN** |
| **D-31** | Local queue integrity envelope (HMAC / hash chain) to make tampering detectable. | Add tamper-*evidence*, not tamper-proofing | Cost/complexity vs a residual that remains HIGH either way. | **OPEN** |
| **D-32** | Expired suspicious event disposition: incident-only submission (X-1, recommended) vs local terminal state (X-2). | X-1 | AR-08 forbids silent deletion; it does not dictate whether an expired incident reaches the server. | **OPEN** |
| **D-33** | Persist a local receipt for online mock attempts so restart does not lose the pointer to the review request. | Persist a minimal receipt (`eventId`, state, no evidence) | AR-09/AR-15 only cover offline rows. | **OPEN** |
| **D-34** | Local `synced` semantics on approval: does an approved `needs_review` row become `synced`? | Yes, on observing the approval, retaining `adminDecision` | The current frozen comment says a decision never changes status (`offline_event.dart:79-80`), which was correct when approval never created a record. It now does. | **OPEN** |
| **D-35** | Incident retention and access scope (extends D-21). | Shorter than attendance retention; admin-only read; no export | Privacy and legal exposure; U-09 unknown. | **OPEN** |
| **D-36** | Final bilingual copy deck (AR/EN) and the internal support script. | The copy in §7.1 | AR-13/AR-14 constrain it but do not finalise wording. | **OPEN** |

### 10.3 Unchanged and still OPEN (from the base report)

D-02, D-05, D-06, D-08, D-09, D-10, D-11, D-13, D-14, D-15, D-15b, D-16, D-17, D-18, D-19b, D-20, D-21, D-22, D-23, D-24. **None of them is closed, altered, or implied by this addendum.** In particular:

- **D-10** (approve a backend at all) is still the gate. This addendum's §6 describes what Option A *would* own; it does not approve Option A.
- **D-19b** (offline ingestion O-2 callable) is still OPEN. AR-10 assumes it; if O-1 is chosen instead, AR-10 cannot be satisfied honestly.
- **D-22** (self-approval ban) is still OPEN and is the only thing standing between T-9 and a mitigation.
- **D-08** (minimum client version) is still OPEN and is required to prevent old clients from bypassing the new flow entirely.

### 10.4 Unchanged and CLOSED (binding, not reopened here)

| ID | Decision | State |
| --- | --- | --- |
| D-01 / D-04 / D-12 | Boolean semantics / `legacy_unverified` history / face verification retired | **CLOSED (WP-02)** |
| D-03 | `pending_review` is not payroll-eligible until approved | **CLOSED (WP-02)** |

### 10.5 Unapproved architecture recommendations referenced here

Listed so they cannot be mistaken for approvals:

- Option A (2nd-gen callables) as the architecture — recommended, unapproved.
- Server-computed Haversine and the accuracy policy — recommended, unapproved thresholds (D-15/D-17/D-18).
- Priority upload for suspicious events — recommended mitigation, unapproved.
- `incidentId = 'inc_' + eventId` — recommended derivation, unapproved (D-31/D-30 territory).
- Treating `signal_unavailable` as not-trusted-but-not-suspicious — inherited from WP-01, not re-decided here.

### 10.6 Implementation and deployment authorisations **not** granted

- No authorisation to modify `offline_capture.dart`, `offline_event.dart`, `offline_database.dart`, `offline_sync.dart`, `attendance_review_store.dart`, `attendance_service.dart`, or `location_trust.dart`.
- No authorisation to add `functions/`, `cloud_functions`, or any callable.
- No authorisation to change `firestore.rules`, `firebase.json`, or any Firebase Console setting.
- No authorisation to deploy, migrate, backfill, or write production data.
- No authorisation to begin WP-04 through WP-08.

---

## 11. Remaining approvals and blockers

### 11.1 Blocking (nothing can be built until these are decided)

| # | Blocker | Owner action |
| --- | --- | --- |
| 1 | **D-10** — approve a backend at all, including billing and a cost cap (U-01) | Explicit approval |
| 2 | **S-0** — approve the architecture and threshold defaults | Sign-off |
| 3 | **D-19b** — offline ingestion path (O-1 vs O-2) | Choose |
| 4 | **D-30** — review-request-first vs `pending_review` attendance doc | Choose |
| 5 | **D-15 / D-15b / D-17 / D-18** — accuracy, radius, boundary, fix age | Choose |
| 6 | **D-22** — self-approval ban | Choose (T-9 depends on it) |
| 7 | **D-08** — minimum client version | Choose (otherwise old clients bypass the flow) |
| 8 | **D-21 / D-35** — retention and incident access, pending U-09 | Legal input |
| 9 | **D-36** — bilingual copy deck and support script | Sign-off |

### 11.2 Non-blocking but required before the relevant step

| # | Item | Required before |
| --- | --- | --- |
| 1 | Incident admin-read rules block (A-1) | Admin UI |
| 2 | Trust columns + migration (A-3) | Capture-path change |
| 3 | `submitOfflineAttendance` outcomes (A-4) | Offline flush change |
| 4 | `decideAttendanceReview` live (A-5) | Incident closure |
| 5 | Rules-test harness (no installed skill) | Rows 12–14 of §9.2 |
| 6 | Cloud Audit Logs + separation of duties (T-10) | Any claim that incidents are tamper-evident |
| 7 | U-06 (payroll consumer) + D-23 | Any payroll claim |
| 8 | U-07 (admins actually use the queue) | Confidence that R-5 is safe |

### 11.3 Permanent limitations that no approval changes

1. **Web/PWA cannot detect mock location.** `platformProvidesMockSignal()` is Android-only; Web and iOS < 15 report `signalUnavailable`. The PWA path is not solved and must not be described as solved.
2. **A modified client can suppress the signal.** T-8 and T-12 are architectural residuals, not bugs.
3. **Client evidence is not tamper-proof.** Stated in §5.1 and repeated here because it is the single easiest thing to misread.
4. **A server geofence does not prove physical presence.** Unchanged from the base report.
5. **Two colluding humans remain undetectable** by any of this.

### 11.4 What the owner can safely say after reading this

> Mock-GPS attempts that the app can see are now recorded, reviewed, and never counted automatically. Attempts the app cannot see — a modified client, a rooted device, a browser — are not detected, and this change does not pretend otherwise.

That sentence is the correct summary. Anything stronger is false.

---

## 12. Explicit no-implementation statement

This task produced **one Markdown file**. It did not:

1. Create, modify, or delete any Dart source file.
2. Modify any test, fixture, or golden file.
3. Modify `firestore.rules`, `firestore.rules.draft`, `firestore.rules.backup-20261021`, or any rules artefact.
4. Modify `firebase.json`, `pubspec.yaml`, `pubspec.lock`, or any build configuration.
5. Create `functions/`, `cloudfunctions/`, or any backend source tree.
6. Add `cloud_functions` or any package dependency.
7. Run `firebase init`, `firebase deploy`, `flutter build`, `flutter test`, or any emulator.
8. Write to Firestore, Storage, or any database.
9. Run a migration, backfill, or bulk update.
10. Change any Firebase Console setting (billing, App Check, region, quota, rules).
11. Modify WP-01's mock-location gate, WP-02's boolean semantics, or the offline policy.
12. Revive face recognition, liveness, or any biometric path.
13. Begin WP-04, WP-05, WP-06, WP-07, or WP-08.
14. Commit, push, merge, rebase, reset, switch branches, or open a pull request.
15. Touch the pre-existing uncommitted work in the tree.

### 12.1 Preservation check

| Prior work | State |
| --- | --- |
| WP-01 mock-location gate (`location_trust.dart`, `offline_capture.dart`) | Intact — no code touched |
| WP-02 boolean semantics (D-01) | Intact — still `false` on every path |
| WP-02 `pending_review` non-eligibility (D-03) | Intact |
| WP-02 `legacy_unverified` history (D-04) | Intact |
| WP-02 face retirement (D-12) | Intact |
| Offline policy 7 d / +2 min / 10 min / 20 / 10 | Intact — recorded, not changed |
| Base WP-03 report | Intact — not overwritten |
| Git branch / HEAD | Unchanged — `ios-pwa` / `59fbea7` |

### 12.2 What this addendum does not claim

- It does not claim mock GPS is detected.
- It does not claim client evidence is trustworthy or tamper-proof.
- It does not claim the incidents are tamper-evident against an operator.
- It does not claim the residual risks in §8 are acceptable — that remains the owner's judgement.
- It does not claim D-30…D-36 are decided.
- It does not claim Option A is approved.

---

## Appendix A — Source anchors used

Verified in the working tree at `59fbea7`.

| Anchor | Lines | Used for |
| --- | --- | --- |
| `firestore.rules` `attendanceCreateOk` | 265-277 | Shape baseline; no `pending_review` create |
| `firestore.rules` `attendanceUpdateOk` | 283-296 | Checkout-only mutation |
| `firestore.rules` `withinOfflineWindow` | 321-325 | 7 d / +2 min |
| `firestore.rules` `attendanceOfflineCreateOk` | 351-368 | `R-0` target |
| `firestore.rules` `reviewApplyCreateBindOk` + latlng note | 466-492, 484-488 | Why a server is required |
| `firestore.rules` review header rationale | 707-734 | Existing review lifecycle |
| `firestore.rules` `reviewCreateKeys` | 739-745 | Strict `hasOnly`; no new key |
| `firestore.rules` `reviewCreateOk` status pin | 785-790 | `pending` + server receipt |
| `firestore.rules` `reviewEventTimeOk` | 808-813 | 216 h / +5 min |
| `firestore.rules` `reviewDecisionOk` | 821-834 | Decision shape |
| `firestore.rules` `reviewApprovedAttendanceBindOk` | 854-873 | Approval ↔ attendance binding |
| `firestore.rules` review read/`get`/`list` | 878-881 | Owner can read own request → disclosure finding |
| `firestore.rules` review create/update/delete | 886-893 | Create-only, no delete |
| `firestore.rules` legacy admin create caveat | 432-436 | G-07 / D-24 unchanged |
| `offline_event.dart` `OfflineEventStatus` | 33-38 | Local status vocabulary |
| `offline_event.dart` one-way decision | 73-80, 568-573 | AR-11 / D-34 |
| `offline_event.dart` frozen identity fields | 108-124 | AR-08 |
| `offline_event.dart` `toMap` | 413-447 | Confirms no trust field exists |
| `offline_capture.dart` mock hard-block | 616-620, 625-630 | The behaviour being replaced |
| `location_trust.dart` statuses/capability | 12-30, 171 lines | `mocked` semantics; platform limits |
| `attendance_service.dart` booleans | 248, 419, 523 | Face-only, always `false` |
| `attendance_service.dart` clock message | 259 | Existing skew UX |
| `attendance_tx_store.dart` | 102, 105 | Offline write shape |
| `offline_tx.dart` policy constants | 16-19 | 7 d / +2 min / 10 min / 20 / 10 |

## Appendix B — Questions the owner should answer before approving D-30…D-36

1. For a suspicious **online** attempt, should the employee see "Submitted — pending confirmation." immediately, or only after the server acknowledges? (§7.1 assumes immediate, which is honest only if the call completed.)
2. Is a review **rejection** something the employee must be told, or is silence acceptable? (§7.1 recommends telling, because the alternative is an employee believing they attended.)
3. Should an approved-then-rejected incident ever be re-openable? (§5.4 recommends never. Re-opening destroys the audit value.)
4. Is a **security incident** about an employee retained for the same period as attendance? (§5.6 recommends shorter. This is the opposite of most people's intuition.)
5. Does the organisation want the admin to see `deviceId` at all, or only a stable pseudonymous reference? (§7.2 lists it, subject to D-21/D-35.)
6. Should `signal_unavailable` (PWA, old iOS) produce any record at all, or is a silent clean path acceptable there? (§2 and §8 assume no incident, which means the PWA remains unprotected.)

---

**Stopping here.** This addendum records approved product behaviour and the design it implies. It does not implement, deploy, or approve anything beyond D-25 … D-29. Further work requires a separate, explicit owner authorisation.
