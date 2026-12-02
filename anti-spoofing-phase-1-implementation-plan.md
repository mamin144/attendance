# Attendance — Anti-Spoofing Phase 1: Implementation Plan

**Document type:** Implementation plan / technical readiness assessment
**Status:** PROPOSAL ONLY — no implementation authorized, no code changed
**Prepared from:** `anti-spoofing-phase-0-security-audit.md` (Phase 0, source of truth) plus independent re-verification of the current working tree
**Repository:** `D:\Default Project\Attendance-main`
**Audit baseline:** branch `ios-pwa`, HEAD `59fbea70ff4b1df6d79b895a858265ab4fed5c12`

---

## Label Legend

Every material statement below carries one of these labels:

| Label | Meaning |
| --- | --- |
| **[CONFIRMED]** | Verified in the current working tree during this Phase 1 pass, with file + line evidence. |
| **[PROPOSED]** | A design decision recommended by this plan. **Not approved, not implemented.** |
| **[UNKNOWN]** | Cannot be determined from repository contents; requires external inspection or deployment evidence. |
| **[CONSOLE]** | Depends on Firebase Console / Google Cloud / Apple Developer state that the repository cannot prove. |
| **[OWNER DECISION]** | A product, policy, payroll, or risk-acceptance choice that the owner must make explicitly. |

Nothing in this document authorizes implementation. Work packages are sequencing proposals only.

---

## 0. Executive Summary

Phase 0 concluded that a mock-location app ("Blue Map") could produce an accepted attendance record. This Phase 1 pass re-verified the current tree and confirms the root cause chain is still fully present:

1. **[CONFIRMED]** The Flutter position pipeline discards the platform mock flag. `_getCurrentLocation()` returns only `({GeoPoint location, double accuracy})` (`lib/features/attendance/cubit/attendance_cubit.dart:751-771`), even though `Position.isMocked` is available from `geolocator_platform_interface` 4.2.6.
2. **[CONFIRMED]** The online service hard-codes verification booleans to `true` on a GPS-only path: `checkInVerified: true` (`lib/features/attendance/service/attendance_service.dart:377`) and `'checkOutVerified': true` (`:209`, `:472`), while `_requirePhoto = false` (`:43`) means no face check runs.
3. **[CONFIRMED]** No server-side geofence exists. Distance is computed only on-device (`AttendanceService.resolveNearestSite` → `SiteMatch.distanceMeters`, `attendance_service.dart:375`), and Firestore Rules never validate `checkInLocation` or `distanceFromOffice` (`attendanceCreateOk()`, `firestore.rules:265-277`).
4. **[CONFIRMED]** Rules accept attendance creation with only a `userId`, day bucket, server `createdAt`, null checkout, status, and a boolean `checkInVerified` — a location is not required at all.
5. **[CONFIRMED]** The PWA shares this exact path. `geolocator_web` 2.2.1 hardcodes `isMocked: false`, so the browser can never supply a genuine mock signal.
6. **[CONFIRMED]** Offline writes already avoid the false-verification lie (`checkInVerified: false`, `attendance_tx_store.dart:102-103`), but they still write **directly into the `attendance` collection** and are indistinguishable from accepted attendance in reporting.

**Conclusion:** the defect is architectural, not a missing `if`. A durable fix requires (a) carrying the mock/trust signal end-to-end, (b) a trusted backend that independently derives acceptance, (c) an independent presence factor for the PWA at minimum, and (d) explicit, auditable pending/review states. This plan proposes that architecture in eight work packages and explicitly separates what exists today from what must be built.

**Bottom line:** no acceptance criterion in §19 is currently satisfied. Several are structurally impossible without the trusted backend.

---

## 1. Baseline and Read-Only Verification

### 1.1 Repository state at Phase 1 start

| Check | Result | Evidence |
| --- | --- | --- |
| Branch | `ios-pwa` | `git rev-parse --abbrev-ref HEAD` |
| HEAD | `59fbea70ff4b1df6d79b895a858265ab4fed5c12` | `git rev-parse HEAD` |
| Matches Phase 0 baseline | Yes | Same branch + commit as the audit report |
| Dirty-status lines | 46 | `git status --short` line count |
| `functions/` directory | Absent | `Test-Path functions` → False |
| `cloudfunctions/` directory | Absent | `Test-Path cloudfunctions` → False |
| Phase 0 report present | Yes | `anti-spoofing-phase-0-security-audit.md` |

**[CONFIRMED]** The working tree contains pre-existing modified, staged, and untracked files (attendance, auth, chat, tasks, tickets, l10n, `pubspec.*`, `test/**`, plus untracked `b4.txt`, `lib/features/leave/**`, `lib/features/overtime/**`). **None were touched by this pass.** The only file created by this assignment is this plan.

### 1.2 Read-only guarantees honored

- No Dart/Kotlin/Swift/JS source modified.
- No `firestore.rules`, Firebase config, dependency, or lockfile modified.
- No formatter, code generator, migration, deploy, commit, push, reset, stash, clean, or checkout executed.
- No Firebase Console or external state changed.
- The Phase 0 report was read only.

### 1.3 Infrastructure reality

| Item | State | Label |
| --- | --- | --- |
| Cloud Functions source in repo | None | **[CONFIRMED]** |
| `firebase.json` sections | Only `hosting`, `firestore`, `flutter` — **no `functions` block** | **[CONFIRMED]** (`firebase.json:1-40`) |
| Hosting target | `build/web` → PWA is a production delivery path | **[CONFIRMED]** (`firebase.json:3`) |
| Firestore rules source | `firestore.rules` | **[CONFIRMED]** (`firebase.json:17`) |
| Node/Cloud Functions runtime, region, billing plan | Not in repo | **[UNKNOWN]** |
| App Check enforcement state | In-code comment says console enforcement is OFF | **[CONSOLE]** (`lib/main.dart:37-54`) |
| Admin/CEO role source | `role in ['admin','ceo']` from own user document | **[CONFIRMED]** (`firestore.rules:50-52`) |

Any Cloud Functions plan is **greenfield**: there is no existing function, no function config, no Node runtime pin, and no deployment history in this repository.

---

## 2. Phase 0 Findings Re-Verified Against the Current Tree

| ID | Phase 0 finding | Current evidence | Status |
| --- | --- | --- | --- |
| F-01 | Mock flag never read | `attendance_cubit.dart:751-771` returns only location + accuracy; no `isMocked` anywhere in `lib/` | **Unchanged** |
| F-02 | GPS-only check-in marked face-verified | `attendance_service.dart:43` (`_requirePhoto = false`), `:377` (`checkInVerified: true`) | **Unchanged** |
| F-03 | Check-out marked verified unconditionally | `attendance_service.dart:209`, `:472` | **Unchanged** |
| F-04 | No server geofence | `resolveNearestSite` is client-side (`attendance_service.dart:116`); rules `attendanceCreateOk()` has no coordinate checks (`firestore.rules:265-277`) | **Unchanged** |
| F-05 | Rules do not require location | `attendanceCreateOk()` checks `userId`, `date`, `createdAt`, `checkOutTime`, `status`, `checkInVerified`, skew, day — no `checkInLocation` | **Unchanged** |
| F-06 | Review coords only range-checked | `firestore.rules:768-771` (lat/lng bounds only); `accuracy` not in `reviewCreateKeys()` (`:739-745`) | **Unchanged** |
| F-07 | PWA can never detect mock | `geolocator_web-2.2.1/lib/src/utils.dart:28` hardcodes `isMocked: false` | **Unchanged** |
| F-08 | Offline writes are honest but land as attendance | `attendance_tx_store.dart:102-103`, `:123`; direct write via `runCheckIn`/`runCheckOut` (`:157+`) | **Unchanged** |
| F-09 | Silent dependency on client trust | `checkInWriteMap` spreads the whole `record.toFirestore()` (`attendance_service.dart:187-191`) | **Unchanged** |
| F-10 | Report layer ignores verification | `report_builder.dart:65-66,168-169` uses times only; duplicate + >300 km/h checks only (`:24,176-183`) | **Unchanged** |

**[CONFIRMED]** Multiple position readings exist and the **best-accuracy** one wins (`attendance_cubit.dart:457-511`). A mocked fix can therefore be selected over a genuine one, and a genuine fix can hide a mocked one. This is why a per-reading trust filter is required, not a post-hoc check on the chosen fix.

---

## 3. Deliverable 1 — Current Architecture

### 3.1 Component map (existing only)

```mermaid
flowchart LR
    subgraph Device["Employee device"]
        UI["Attendance UI<br/>attendance_tab.dart / view"]
        CUBIT["AttendanceCubit<br/>attendance_cubit.dart"]
        SVC["AttendanceService<br/>attendance_service.dart"]
        OFFCAP["OfflineCaptureService<br/>offline_capture.dart"]
        QUEUE["SQLite OfflineQueue<br/>offline_database.dart"]
        SYNC["OfflineSyncService<br/>offline_sync.dart"]
        GEO["Geolocator plugin<br/>Position.isMocked available, unused"]
        DEV["DeviceIdentityProvider<br/>device_identity.dart"]
    end

    subgraph Firebase["Firebase project attendance-c4f81"]
        AUTH["Firebase Auth"]
        FS["Cloud Firestore"]
        ST["Cloud Storage"]
        HOST["Hosting build/web - PWA"]
        AC["App Check<br/>activation only, enforcement unknown"]
    end

    UI --> CUBIT
    CUBIT --> GEO
    CUBIT --> SVC
    CUBIT --> OFFCAP
    OFFCAP --> QUEUE
    SYNC --> QUEUE
    SVC --> FS
    SYNC --> FS
    OFFCAP --> DEV
    SVC --> AUTH
    SVC --> ST
    CUBIT --> FS
    HOST -.serves.-> Device
    AC -.attests.-> FS
```

### 3.2 Trust boundary today

**[CONFIRMED]** The entire attendance decision is on the device:

- Site resolution and distance: `AttendanceService.resolveNearestSite` (`attendance_service.dart:116`) using `SiteMatch.rangeVerdict` (`site_match.dart:61-81`).
- Accuracy tolerance: `maxAccuracyForOutsideRejectMeters = 50.0` (`site_match.dart:58`).
- Verification booleans: hard-coded `true` (`attendance_service.dart:209,377,472`).
- Clock sanity: `ensureClockSane()` fails **open** (`attendance_service.dart:245-256`).
- Device binding: `ensureSessionStillBound()` fails **open** (`attendance_service.dart:279-299`).
- The only effective server constraint is Firestore Rules' `withinServerSkew` (`firestore.rules:247-250`) and day-bucket pinning (`:256-263`).

**[CONFIRMED]** Rules are the only server-enforced control, and they enforce **shape and ownership**, not **truth**. A compromised client can satisfy every rule with fabricated coordinates.

### 3.3 Existing attendance document shape

From `AttendanceRecord.toFirestore()` (`lib/features/attendance/model/attendance_record.dart:89-105`) and the write maps:

`id`, `userId`, `userName`, `department`, `date`, `checkInTime`, `checkOutTime`, `checkInLocation`, `checkOutLocation`, `checkInPhotoUrl`, `checkOutPhotoUrl`, `checkInSiteId`, `checkInSiteName`, `checkOutSiteId`, `checkOutSiteName`, `distanceFromOffice`, `checkInVerified`, `checkOutVerified`, `status`, `createdAt`, plus offline markers `origin`, `deviceCheckInEventId`, `deviceEventTime`, `deviceCheckOutEventId`, `deviceCheckOutTime`.

**Document ID convention [CONFIRMED]:** online uses `'${user.uid}_${today.millisecondsSinceEpoch}'` where `today = _normalizeDate(DateTime.now())` (`attendance_service.dart:356,365`). Offline uses `'${ownerUid}_${midnight.millisecondsSinceEpoch}'` (`offline_event.dart:379`). Both resolve to **uid + local-midnight**, i.e. one document per employee per local day. This is the natural idempotency key and must be preserved.

---

## 4. Deliverables 3–6 (Current Flows)

### 4.1 Current online check-in sequence

```mermaid
sequenceDiagram
    autonumber
    participant E as Employee
    participant C as AttendanceCubit
    participant G as Geolocator
    participant S as AttendanceService
    participant F as Firestore

    E->>C: tap Check In
    C->>C: _loadLocalOfflineSummary()
    C->>C: ensureLocationReady()
    C->>G: 1..5 x getCurrentPosition
    G-->>C: Position list
    C->>C: pick best accuracy, DROP isMocked
    C->>S: previewNearestSite(lat,lng,accuracy)
    S-->>C: SiteMatch
    alt inside
        C->>S: checkIn(user, location, accuracy)
        S->>S: ensureClockSane (fails open)
        S->>S: ensureSessionStillBound (fails open)
        S->>S: resolveNearestSite again
        S->>F: set(uid_day, {checkInVerified:true, distanceFromOffice:client})
        F-->>S: accepted by rules if shape valid
        S-->>C: AttendanceRecord
        C-->>E: success
    else boundary/outside or network failure
        C->>C: _captureOffline() -> SQLite
    end
```

### 4.2 Current online check-out sequence

```mermaid
sequenceDiagram
    autonumber
    participant E as Employee
    participant C as AttendanceCubit
    participant S as AttendanceService
    participant F as Firestore

    E->>C: tap Check Out
    C->>C: _loadLocalOfflineSummary() / ensureLocationReady()
    C->>C: _getCurrentLocation() (isMocked dropped)
    C->>S: checkOut(user, location, accuracy)
    S->>S: ensureClockSane / ensureSessionStillBound (both fail open)
    S->>S: resolveNearestSite (independent of check-in site)
    S->>F: update(uid_day, {checkOutTime:serverTs, checkOutVerified:true, ...})
    Note over F: rules allow only the 6 checkout keys,<br/>require checkOutTime within skew and >= checkInTime
    F-->>S: accepted
    S-->>C: AttendanceRecord
```

### 4.3 Current offline capture and sync

```mermaid
sequenceDiagram
    autonumber
    participant E as Employee
    participant C as AttendanceCubit
    participant O as OfflineCaptureService
    participant Q as SQLite Queue
    participant Y as OfflineSyncService
    participant F as Firestore

    E->>C: punch while offline
    C->>O: captureCheckIn / captureCheckOut
    O->>O: bootstrap.evaluateStartup() (session, binding, site cache freshness)
    O->>O: _resolveEligibleSite (up to N readings, spread check)
    O->>Q: insert event (lat, lng, accuracy, site snapshot, deviceId, eventId)
    Note over O: No isMocked stored; no independent presence evidence
    E->>Y: connectivity returns
    Y->>Y: profile gate + cached binding recheck
    Y->>Y: read sites, ntp probe
    Y->>Y: per-event checks: attempts, siteCacheStale, site match, 7-day window
    Y->>F: transaction set/update attendance doc (verified flags false)
    F-->>Y: written / alreadyAccepted / conflict / noCheckIn
    Y->>Q: markSynced or markNeedsReview(reason)
```

**Current offline policy [CONFIRMED]:** 7-day absolute window (`offline_policy.dart:23`, `offline_tx.dart:16`; rules `withinOfflineWindow`, `firestore.rules:321-325`). Events older than 7 days are denied; stale-but-usable site cache (≤7 days) is flagged and routed to review at sync (`offline_sync.dart:341-350`).

### 4.4 Current write-path inventory

| # | Path | Actor | Target | Mechanism | Rules branch |
| --- | --- | --- | --- | --- | --- |
| W1 | Online check-in | Employee | `attendance/{uid_day}` create | Client `set` | `attendanceCreateOk()` (`firestore.rules:265-277`) |
| W2 | Online check-out | Employee | `attendance/{uid_day}` update | Client `update`/merge | `attendanceUpdateOk()` (`:283-296`) |
| W3 | Offline check-in create | Employee | same doc | Client transaction `set` | `attendanceOfflineCreateOk(recordId)` (`:351+`) |
| W4 | Offline check-out update | Employee | same doc | Client transaction `update` | offline update branch |
| W5 | Review request submit | Employee | `attendance_review_requests/{eventId}` create | Client set | `reviewCreateOk()` (`:754-791`) |
| W6 | Review approval apply | Admin/CEO | `attendance` create/update + review update | Client transaction | `reviewApplyCreateOk(recordId)` (`:656`), `reviewApprovedAttendanceBindOk` (`:854-873`) |
| W7 | Attendance delete | Admin/CEO | `attendance/{id}` delete | Client delete | `:673-675` |
| W8 | Site create/update | Admin/CEO | `attendance_sites/{id}` | Client | `:618-632` |
| W9 | User role/status/binding | Admin/CEO (own fields for binding) | `users/{uid}` | Client | `:594-608` |

**[CONFIRMED]** There is **no** in-app administrative attendance edit/delete UI beyond the rules-level admin delete. Site deletion is disabled (`firestore.rules:632`). Reporting is read-only and client-side (`ReportBuilder`).

**Implication:** W1–W6 must migrate to the trusted backend; W7 must become an audited server operation or remain tightly admin-gated; W8 stays admin-gated (it is configuration, not evidence) but must be re-validated server-side at decision time.

---

## 5. Root Cause Chain

```mermaid
flowchart TD
    A["Platform reports isMocked / isSimulatedBySoftware"] -->|"dropped at cubit:751-771"| B["Only lat/lng/accuracy reach the service"]
    B --> C["Client computes distance and range verdict"]
    C --> D["Client writes checkInVerified true / checkOutVerified true"]
    D --> E["Rules validate shape and ownership only"]
    E --> F["No server geofence, no presence evidence, no replay defense"]
    F --> G["Spoofed fix is indistinguishable from genuine attendance"]
    H["PWA: web plugin hardcodes isMocked false"] --> B
```

**[CONFIRMED]** Fixing only step A–B (reading `isMocked`) addresses Android/iOS native but **not** the PWA and **not** a modified client. That is why D1 requires server authority plus independent presence, and D2 requires QR for the PWA.

---

## 6. Deliverable 2 — Proposed Trusted Attendance Architecture

> **[PROPOSED]** Everything in this section and §7–§17 is a design proposal. None of it exists in the repository.

### 6.1 Target components

```mermaid
flowchart LR
    subgraph Clients["Clients"]
        AND["Android app<br/>Flutter + native signals"]
        IOS["iOS native app<br/>Core Location + App Attest"]
        PWA["iOS PWA<br/>Flutter web"]
        DISP["Site display<br/>admin web / tablet"]
        ADM["Admin review console<br/>existing app surface"]
    end

    subgraph API["Trusted backend - NEW"]
        CF1["attendanceCheckIn"]
        CF2["attendanceCheckOut"]
        CF3["submitOfflineAttendance"]
        CF4["issueQrChallenge"]
        CF5["decideAttendanceReview"]
        LIB["Shared validation lib<br/>geofence, time, policy, evidence"]
    end

    subgraph Data["Firestore"]
        ATT["attendance"]
        QR["qr_challenges - NEW"]
        QRD["qr_display_sessions - NEW"]
        DEC["attendance_decisions - NEW audit"]
        REV["attendance_review_requests"]
        SITE["attendance_sites"]
        USR["users"]
        DEV["device_attestations - NEW"]
    end

    subgraph Platform["Firebase platform"]
        AUTH["Auth"]
        FS["Firestore"]
        ST["Storage"]
        AC["App Check"]
        INT["Play Integrity / DeviceCheck / App Attest"]
    end

    AND --> CF1
    IOS --> CF1
    PWA --> CF1
    AND --> CF2
    IOS --> CF2
    PWA --> CF2
    AND --> CF3
    IOS --> CF3
    PWA --> CF3
    DISP --> CF4
    ADM --> CF5
    CF1 --> LIB
    CF2 --> LIB
    CF3 --> LIB
    CF5 --> LIB
    LIB --> ATT
    LIB --> QR
    LIB --> DEC
    LIB --> REV
    LIB --> SITE
    LIB --> USR
    LIB --> DEV
    CF1 --> AUTH
    CF4 --> QR
    AC --> CF1
    INT --> DEV
```

### 6.2 Trust model (proposed)

| Decision | Owner | Rationale |
| --- | --- | --- |
| Is this employee active and authorized? | Server (Auth + `users` read) | Client cannot be trusted; Admin SDK bypasses rules. |
| Is the device the bound device? | Server (`users.boundDeviceId` + submitted `deviceId` + attestation) | Binding is currently client-checked. |
| Is the coordinate inside the site? | Server (Haversine in Node) | Rules lack trig; see §6.3. |
| Is the fix fresh and precise enough? | Server (timestamp + accuracy policy) | Client timestamps are claims (preserve separately). |
| Was there independent presence? | Server (QR redemption evidence, or policy-approved substitute) | GPS alone must never authorize. |
| Is this a duplicate/replay? | Server (doc ID + event ID + QR token ledger) | Atomic transaction. |
| May this state transition happen? | Server (state machine) | Client may not skip states. |
| What is stored in verification fields? | Server only | See §12 (D3 semantics). |

### 6.3 Why the geofence must be server-side

**[CONFIRMED]** Firestore Rules `math` has no trigonometric functions (no `sin`, `cos`, `atan2`, `sqrt` with the needed precision for a full Haversine). Rules therefore **cannot** implement the existing `SiteMatch` distance math. **[PROPOSED]** The authoritative distance is computed in Cloud Functions (Node.js), and rules only enforce access boundaries and document shape. This is a hard architectural constraint, not a preference.

### 6.4 Centralized location-trust model (proposed)

**[PROPOSED]** Replace scattered checks with one value object carried end-to-end:

```
LocationEvidence {
  latitude, longitude, accuracyMeters,
  fixTimestampMs,                 // platform fix time (claim)
  platformMocked: bool?,          // Android/iOS native; null when platform cannot say
  platformMockedSource: string,   // 'android_is_mocked' | 'ios_simulated' | 'unavailable'
  provider: string,               // 'gps' | 'network' | 'fused' | 'unknown'
  readingsConsidered: int,
  readingsRejectedMocked: int
}
```

Rules for using it:

1. **Collect**: keep the platform flag with each reading, not just the winner.
2. **Local prefilter**: reject a submit only on a **positive** mock signal. Never treat absence as proof.
3. **Selection**: discard mocked readings before best-accuracy selection; if all readings are mocked, deny locally.
4. **Transport**: send the full evidence envelope to the server, not just coordinates.
5. **Server**: re-derive acceptance. The client verdict is advisory only.
6. **PWA**: `platformMocked == null` always. Never interpret `isMocked: false` as genuine.

---

## 7. Proposed Flows (Deliverables 3–6, Proposed)

### 7.1 Proposed check-in sequence

```mermaid
sequenceDiagram
    autonumber
    participant E as Employee
    participant C as Client
    participant Q as QR display
    participant Fn as attendanceCheckIn
    participant FS as Firestore

    E->>C: tap Check In
    C->>C: collect LocationEvidence (keep isMocked per reading)
    C->>C: reject if all readings positively mocked
    E->>Q: scan / read dynamic QR
    Q-->>C: challengeId + token
    C->>Fn: {siteId, coords, accuracy, fixTime, mockEvidence, qrToken, deviceId, clientEventId}
    Fn->>Fn: verify App Check + Auth + active user + bound device
    Fn->>FS: read user, site, qr_challenge
    Fn->>Fn: validate QR signature/expiry/one-time/action/site
    Fn->>Fn: Haversine distance vs radius + accuracy policy
    Fn->>Fn: validate freshness + server window + transition
    Fn->>FS: transaction: create attendance with SERVER-derived fields
    Fn->>FS: consume QR token atomically + append decision log
    Fn-->>C: {accepted, presenceStatus, verificationMethod, record}
    C-->>E: success or explicit reason
```

### 7.2 Proposed check-out sequence

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant Fn as attendanceCheckOut
    participant FS as Firestore

    C->>C: collect LocationEvidence
    C->>Fn: {dayKey/serverDocId, coords, accuracy, mockEvidence, qrToken, deviceId, clientEventId}
    Fn->>FS: read existing attendance doc
    Fn->>Fn: require accepted check-in, no existing checkout
    Fn->>Fn: verify QR bound to action=out and this employee
    Fn->>Fn: recompute geofence + freshness + server time
    Fn->>FS: transaction: set only checkout fields + server-derived presence fields
    Fn-->>C: accepted / alreadyAccepted / conflict / rejected(reason)
```

### 7.3 Proposed online path with graceful degradation

**[PROPOSED]** If the QR display is unreachable, check-in must **not** fall back to GPS-only acceptance. It may:

- accept a **recent, unexpired** challenge token the employee already holds (short grace), or
- route to `NEEDS_REVIEW` with the location evidence preserved, or
- fail closed with a clear "presence verification unavailable" message.

**[OWNER DECISION]** Which of these is acceptable operationally (§21, D-05).

### 7.4 Proposed offline capture and sync

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant Q as SQLite Queue
    participant Fn as submitOfflineAttendance
    participant FS as Firestore

    Note over C: OFFLINE - capture only, no acceptance claim
    C->>C: collect evidence; store isMocked per reading; store optional QR token
    C->>Q: insert event {eventId, captureTimeMs, coords, accuracy, mock, site snapshot, deviceId}
    Note over Q: status=PENDING locally; never "verified"

    Note over C: ONLINE - replay to server
    C->>Fn: batch of events with clientEventId + capture timestamps
    Fn->>Fn: auth, active, binding, App Check
    Fn->>Fn: per event: 7-day window, site config, Haversine, replay check
    alt sufficient evidence
        Fn->>FS: create/update attendance with presenceVerified=true + method
    else insufficient evidence
        Fn->>FS: create attendance with presenceStatus=pending_review, payrollEligible=false
        Fn->>FS: create review request
    else invalid
        Fn->>FS: reject; return reason; do not write attendance
    end
    Fn-->>C: per-event outcome
    C->>Q: mark synced / needs_review / rejected
```

**[PROPOSED] Key offline honesty rule:** an offline event never becomes `presenceVerified: true` merely because it synced. It becomes verified only if the server finds independent presence evidence acceptable under policy (for example a QR token captured while online, or a policy-approved device-attestation path). Otherwise it lands in `pending_review` and is excluded from straight-through payroll until a human decides.

---

## 8. Deliverable 7 — QR Challenge Lifecycle

> **[PROPOSED]** This QR system does not exist today. It is the independent presence factor.

### 8.1 Design constraints

- Target scale: ~10–30 employees, multiple sites.
- Never static. Never a site-wide permanent code.
- Short validity, one-time consumption, employee/action binding.
- Must work for PWA, which cannot prove device integrity.
- Must degrade predictably when the display loses connectivity.

### 8.2 Challenge lifecycle

```mermaid
stateDiagram-v2
    [*] --> Issued: display requests challenge
    Issued --> Displayed: pushed to site screen
    Displayed --> Redeemed: employee redeems within TTL
    Displayed --> Expired: TTL elapsed
    Redeemed --> Consumed: atomic transaction commits
    Issued --> Revoked: display rotates or admin revokes
    Expired --> [*]
    Consumed --> [*]
    Revoked --> [*]
```

### 8.3 Token design

| Property | Proposal |
| --- | --- |
| Format | Opaque 256-bit random, base64url; **not** a JWT carrying trust |
| Server record | `qr_challenges/{challengeId}`: `siteId`, `actionScope` (`in`/`out`/`both`), `nonce`, `issuedAt`, `expiresAt`, `status`, `redeemedBy`, `redeemedAt`, `displaySessionId`, `policyVersion` |
| TTL | 45–60 s recommended; max 90 s |
| Rotation | Display requests a new challenge before expiry; old one moves to `revoked` |
| Binding | Challenge is bound to `siteId`; redemption binds `uid` + `action` + `deviceId` at consume time |
| One-time | Atomic transaction: `status == 'issued'` → `consumed`; second attempt fails |
| Action separation | A token issued for `in` cannot satisfy `out` unless `actionScope == both` |
| Transport | Callable function; never a client-written Firestore doc |
| Screenshot defense | Short TTL + one-time + per-employee binding + consumption ledger |
| Relay defense | Short TTL + rotation + anomaly detection on redemption source + rate limits |

### 8.4 Display device

**[PROPOSED]** A site display (admin web page or tablet) authenticated as an admin/manager requests challenges via `issueQrChallenge`. The display holds no long-lived secret beyond its own Firebase session. Screenshot of the display is possible; the TTL bounds the window.

### 8.5 Honest limitations

- A photo of a live QR **can** be relayed to an off-site colleague within the TTL. One-time consumption makes it a race, not a guarantee.
- An on-site colleague can intentionally share a fresh token. No software-only design eliminates collusion.
- **[PROPOSED]** Reduce with: 45 s TTL, single-use, per-employee binding, anomaly scoring (same token redeemed from two geohashes / two IPs / two devices), and review of repeat pairings.
- **[OWNER DECISION]** Whether to add a second factor later (BLE proximity, NFC tag, or supervised kiosk) for high-assurance sites.

### 8.6 Failure behavior

| Condition | Behavior |
| --- | --- |
| Display offline | It cannot mint new challenges. Existing unexpired token remains redeemable until TTL. After that, check-in routes to `NEEDS_REVIEW` or fails with a clear message per D-05. |
| Display reconnects | New challenge issued; old ones revoked. |
| Employee offline | Offline capture may store a token captured earlier only if still unexpired at capture; otherwise no presence evidence → pending review. |
| Server clock skew | Server time is authoritative; TTL uses server time only. |

---

## 9. Deliverable 8 — Firebase Security Boundary

### 9.1 Boundary diagram

```mermaid
flowchart TB
    subgraph Untrusted["UNTRUSTED - everything here can be modified"]
        APP["Flutter app code"]
        WEB["PWA JavaScript"]
        RUNTIME["Device OS / root / mock provider"]
        CLAIMS["Client-supplied fields:<br/>checkInVerified, checkOutVerified,<br/>distanceFromOffice, isAuthorized, isApproved,<br/>presenceVerified, coordinates, timestamps"]
    end

    subgraph Boundary["TRUST BOUNDARY"]
        RULES["Firestore Rules<br/>access + shape only, no trig"]
        APPC["App Check<br/>console-enforced attestation"]
    end

    subgraph Trusted["TRUSTED - server-controlled"]
        FN["Cloud Functions<br/>Admin SDK"]
        EVAL["Validation library<br/>identity, binding, geofence,<br/>time, QR, transitions, replay"]
        SERVERTS["Server timestamps<br/>request.time / Date.now"]
    end

    subgraph Store["Persistent state"]
        ATT["attendance"]
        LOG["attendance_decisions - immutable audit"]
    end

    CLAIMS --> RULES
    APP --> RULES
    WEB --> RULES
    APP --> APPC
    APPC --> FN
    RULES -->|"deny direct protected writes"| ATT
    FN --> EVAL
    EVAL --> SERVERTS
    EVAL --> ATT
    EVAL --> LOG
```

### 9.2 Rules posture (proposed)

| Collection | Current | Proposed |
| --- | --- | --- |
| `attendance` create | Owner + bound + shape (`:650-656`) | **Deny all client creates.** Server-only via callable. |
| `attendance` update | Owner checkout keys (`:663-669`) | **Deny all client updates.** Server-only. |
| `attendance` delete | Admin (`:673-675`) | Deny client delete; audited server operation. |
| `attendance` read | Admin / owner / same-department (`:642-647`) | Unchanged initially. |
| `attendance_review_requests` create | Owner + bound + shape (`:886-889`) | Deny client create; server creates on decision. |
| `attendance_review_requests` update | Admin decision (`:891`) | Deny; server decision function only. |
| `attendance_sites` write | Admin (`:618-632`) | Keep admin-gated; server re-reads at decision time. |
| `users` write | Admin fields / self binding (`:594-608`) | Keep, but server validates binding changes. |
| `qr_challenges`, `attendance_decisions` | Do not exist | **Deny all client access.** Server-only. |

### 9.3 Sequencing constraint (critical)

**[CONFIRMED]** Admin review apply currently writes attendance from the **client** (`firestore.rules:656`, `:854-873`). A rules lockdown that lands before the new admin path ships would break the review workflow. Therefore:

1. Ship server functions with shadow/dual-write.
2. Migrate the admin review apply to `decideAttendanceReview`.
3. Only then deny direct attendance writes, gated on release-version enforcement.

**[OWNER DECISION]** Whether a forced-update window is acceptable, or whether old clients must keep working read-only for a period (§21, D-08).

---

## 10. Deliverable 9 — Platform Capability Comparison

| Capability | Android native | iOS native | iOS PWA |
| --- | --- | --- | --- |
| Mock/simulated location signal | `Position.isMocked` from `Location.isMocked` (`LocationMapper.java:20,62-67`, plugin 4.6.2) | `isSimulatedBySoftware` mapped to `isMocked` (`LocationMapper.m:68`, plugin 2.3.13) | **None.** `geolocator_web` hardcodes `false` (`utils.dart:28`) |
| Reliable detection of all spoofing | No — root/instrumentation can defeat it | No — jailbreak/tweaks can defeat it | No |
| Strong app attestation | Play Integrity | App Attest / DeviceCheck | None |
| Device binding identity | `ANDROID_ID` (`device_identity.dart:89-101`) | `identifierForVendor` (`:105-113`) | Browser installation ID (`web_installation_identity.dart`) |
| Server-side geofence | Yes (same callable) | Yes | Yes |
| Independent presence factor | Dynamic QR | Dynamic QR | **Dynamic QR mandatory** |
| Client code tamper resistance | Medium | Medium–high | Low |
| Can a modified client forge the submit? | Yes (attestation is the counter) | Yes (attestation is the counter) | Yes, easily |
| Residual risk after proposal | Rooted device with attestation bypass + on-site collusion | Jailbroken device + collusion | Relay/screenshot within TTL + collusion |

**[PROPOSED] Policy:** QR is mandatory for PWA. For native, evaluate unified QR for all platforms (see §21, D-02). **[CONFIRMED]** No client-side check can make the PWA trustworthy; only the server + independent factor can.

---

## 11. Deliverable 10 — Data Model Changes

> **[PROPOSED]** All new fields are additive. Existing fields are not renamed or repurposed.

### 11.1 `attendance` — new fields

| Field | Type | Written by | Semantics |
| --- | --- | --- | --- |
| `checkInPresenceVerified` | bool | Server only | Server concluded presence evidence was sufficient at check-in. |
| `checkInVerificationMethod` | string enum | Server only | `face`, `qr_plus_gps`, `qr_offline_captured`, `attested_gps`, `manual_admin`, `legacy_unverified` |
| `checkOutPresenceVerified` | bool | Server only | Same for check-out. |
| `checkOutVerificationMethod` | string enum | Server only | Same enum. |
| `presenceStatus` | string enum | Server only | `pending`, `accepted`, `needs_review`, `rejected` |
| `payrollEligible` | bool | Server only | Derived; `false` while pending/review. |
| `serverEvaluatedAt` | timestamp | Server only | `request.time` of the decision. |
| `policyVersion` | string | Server only | Which ruleset accepted/denied. |
| `checkInDistanceMeters` | number | Server only | Authoritative Haversine distance. |
| `checkOutDistanceMeters` | number | Server only | Same for checkout. |
| `clientClaimedDistanceMeters` | number? | Server (copied from input) | Fraud analytics only; never used for acceptance. |
| `checkInEvidence` | map | Server only | `{accuracy, fixTime, mocked, mockedSource, provider, qrChallengeId, qrRedeemedAt, deviceId, attestation}` |
| `checkOutEvidence` | map | Server only | Same shape. |
| `checkInDeviceId` | string | Server only | Bound device that performed the punch. |
| `checkOutDeviceId` | string | Server only | Same. |
| `clientEventId` | string | Server (echo) | Idempotency key for retries. |

### 11.2 Preserved fields (D3)

| Field | Decision |
| --- | --- |
| `checkInVerified` | **Keep.** Historical meaning = face verification passed. Must become **false** on the GPS-only path (currently incorrect `true`). Historical records are left untouched. |
| `checkOutVerified` | **Keep.** Same correction: `false` unless a real face check passed. |
| `distanceFromOffice` | **Keep.** Becomes server-computed. Historical values remain as recorded. |

**[OWNER DECISION]** Historical records with `checkInVerified: true` from GPS-only attendance are factually wrong but must not be rewritten (audit integrity). Reporting should treat pre-migration rows as `legacy_unverified` rather than face-verified (§21, D-04).

### 11.3 New collections

| Collection | Purpose | Access |
| --- | --- | --- |
| `qr_challenges/{challengeId}` | Live token ledger, TTL, consumption | Server only |
| `qr_display_sessions/{sessionId}` | Display device registration/heartbeat | Server only |
| `attendance_decisions/{decisionId}` | Immutable decision audit log | Admin read; server write |
| `device_attestations/{uid}` | Latest attestation verdict + timestamp | Server only (admin read optional) |

### 11.4 Backward compatibility

- All new fields are additive; `AttendanceRecord.fromFirestore` already tolerates missing keys (`attendance_record.dart:68-75`).
- Old clients that omit new fields remain readable.
- Rules must not require new fields until the enforced client version ships.
- Reporting and payroll must tolerate missing `presenceStatus` (treat as `legacy`), then transition.

---

## 12. Deliverable 11 — Backend Contract Proposals

> **[PROPOSED]** All functions are HTTPS callables, region-pinned, Node runtime, Admin SDK. Every function independently performs full authorization — Admin SDK bypasses rules.

### 12.1 Shared validation order (all attendance functions)

1. App Check token valid (when enforced).
2. Auth present; `uid` matches request.
3. `users/{uid}` exists, `status == active`.
4. `boundDeviceId` matches submitted `deviceId` (or approved exception).
5. Action/state transition legal.
6. Site exists, `isActive == true`, geometry sane.
7. Coordinates in range; accuracy within policy; fix timestamp fresh.
8. Haversine distance ≤ `radiusMeters` under the accuracy policy.
9. Server time window (attendance window + 7-day offline window for offline path).
10. QR token valid, unexpired, unconsumed, action- and site-bound.
11. Idempotency: existing doc/event state.
12. Write authoritative fields + decision log atomically.

### 12.2 `attendanceCheckIn`

| Item | Proposal |
| --- | --- |
| Input | `{siteId, latitude, longitude, accuracyMeters, fixTimestampMs, mocked, mockedSource, provider, qrToken, deviceId, clientEventId, clientClaimedDistanceMeters?}` |
| Auth | Signed-in, active, bound; App Check enforced when live |
| Reads | `users/{uid}`, `attendance_sites/{siteId}`, `qr_challenges/*` |
| Writes | `attendance/{uid_dayKey}` create; `qr_challenges` consume; `attendance_decisions` append |
| Server-derived | `checkInTime`, `createdAt`, `distanceFromOffice`, `checkInPresenceVerified`, `checkInVerificationMethod`, `presenceStatus`, `payrollEligible`, `policyVersion`, evidence map |
| Idempotency | Same `clientEventId` + same doc returns `alreadyAccepted`; conflicting payload returns `conflict` |
| Errors | `unauthenticated`, `permission-denied`, `failed-precondition` (inactive/unbound), `invalid-argument`, `already-exists`, `resource-exhausted` (rate) |
| Never trusted | `checkInVerified`, any presence boolean, distance, `isAuthorized` |

### 12.3 `attendanceCheckOut`

| Item | Proposal |
| --- | --- |
| Input | `{serverDocId, latitude, longitude, accuracyMeters, fixTimestampMs, mocked, mockedSource, provider, qrToken, deviceId, clientEventId}` |
| Preconditions | Accepted check-in exists; `checkOutTime == null` |
| Writes | Update only `checkOut*` + server presence fields + decision log; consume QR |
| Idempotency | Repeat with same `clientEventId` returns `alreadyAccepted` |
| Errors | `no-check-in`, `already-checked-out`, `conflict`, `permission-denied`, `invalid-argument` |

### 12.4 `submitOfflineAttendance`

| Item | Proposal |
| --- | --- |
| Input | `{events: [{clientEventId, kind, captureTimestampMs, latitude, longitude, accuracyMeters, mocked, mockedSource, siteId, siteSnapshot, qrToken?, deviceId}]}` (bounded batch) |
| Preconditions | Each event ≤ 7 days old; site config valid at decision time or snapshot explicitly reviewed |
| Decision | Recompute geofence; accept only with sufficient independent evidence; otherwise `pending_review` + review doc |
| Writes | Attendance doc with `origin: offline`, explicit `presenceStatus`; review request when pending |
| Idempotency | `clientEventId` and `(uid, dayKey, kind)` both unique |
| Errors | Per-event results, never all-or-nothing, so one bad event cannot block a queue |

### 12.5 `issueQrChallenge`

| Item | Proposal |
| --- | --- |
| Input | `{siteId, actionScope}` |
| Auth | Admin/CEO, or a registered display session; App Check |
| Writes | `qr_challenges` create; revoke prior challenge for that display/site |
| Output | `{challengeId, token, expiresAt, refreshAfterMs}` |
| Errors | `permission-denied`, `failed-precondition` (inactive site), `resource-exhausted` (rate) |

### 12.6 `decideAttendanceReview`

| Item | Proposal |
| --- | --- |
| Input | `{reviewId, decision: accept|reject, note}` |
| Auth | Admin/CEO |
| Writes | Attendance apply (create or checkout apply), review status, decision log |
| Idempotency | Decision is terminal; repeat returns existing verdict |
| Errors | `not-found`, `already-decided`, `failed-precondition` |

### 12.7 `getAttendancePolicy` (support)

| Item | Proposal |
| --- | --- |
| Purpose | Client fetches active policy version, QR requirement per platform, accuracy thresholds, offline rules |
| Auth | Signed-in |
| Output | Read-only policy document |

**[UNKNOWN]** Exact Node runtime, region, memory, timeout, and whether the Firebase project is on Blaze (required for outbound network and Cloud Functions). **[CONSOLE]**

---

## 13. Deliverable 12 — Authorization Matrix

Legend: ✅ allowed, ❌ denied, ⚠ conditional, — not applicable.

| Actor | Read own attendance | Read all attendance | Create attendance | Update checkout | Submit offline batch | Create QR challenge | Redeem QR | Decide review | Write sites | Delete attendance |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Employee (active, bound) | ✅ | ❌ | ✅ via server | ✅ via server | ✅ via server | ❌ | ✅ | ❌ | ❌ | ❌ |
| Employee (inactive) | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |
| Employee (unbound) | ✅ | ❌ | ⚠ if policy allows re-bind | ⚠ | ⚠ | ❌ | ⚠ | ❌ | ❌ | ❌ |
| Manager (same department) | ✅ | ⚠ own dept | ✅ via server | ✅ via server | ✅ via server | ⚠ if display | ✅ | ❌ | ❌ | ❌ |
| Admin / CEO | ✅ | ✅ | ✅ via server | ✅ via server | ✅ via server | ✅ | ✅ | ✅ | ✅ | ✅ audited only |
| Site display session | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ own site | ❌ | ❌ | ❌ | ❌ |
| Anonymous | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |
| Direct Firestore client | ❌ | per rules | ❌ after lockdown | ❌ after lockdown | ❌ | ❌ | ❌ | ❌ | ⚠ admin rules | ❌ |

**[CONFIRMED] Current gaps this matrix fixes:** employees can write attendance directly; employees set their own verification booleans; admins can delete attendance without an audit trail; review decisions can be applied client-side.

---

## 14. Deliverable 13 — Failure-State Matrix

| # | Condition | Server decision | Attendance state | Employee-facing message | Retry |
| --- | --- | --- | --- | --- | --- |
| FS-01 | Android/iOS fix positively mocked | Reject | No write | "Mock location detected. Turn off mock/simulated location and try again." | After disabling |
| FS-02 | All readings mocked | Reject locally + server | No write | Same | After disabling |
| FS-03 | PWA without QR | Reject | No write | "Scan the site QR code to check in." | With QR |
| FS-04 | QR expired | Reject | No write | "This code expired. Scan the current code." | With fresh QR |
| FS-05 | QR already consumed | Reject | No write | "This code was already used. Scan the current code." | With fresh QR |
| FS-06 | QR site mismatch | Reject | No write | "This code belongs to another site." | Correct site |
| FS-07 | QR action mismatch | Reject | No write | "This code is for check-in, not check-out." | Correct action |
| FS-08 | Coordinates outside geofence | Reject | No write | "You are outside the site boundary." | Move closer |
| FS-09 | Accuracy too poor | Reject or boundary review per policy | No write / pending | "GPS signal is weak. Move to open sky." | Re-acquire |
| FS-10 | Stale fix | Reject | No write | "Location is out of date. Trying again." | Re-acquire |
| FS-11 | Account inactive | Reject | No write | "Your account is inactive. Contact your administrator." | No |
| FS-12 | Device unbound / rebound | Reject | No write | "This device is not bound to your account." | Sign in online |
| FS-13 | Already checked in | Idempotent success or conflict | Existing | "You are already checked in." | No |
| FS-14 | Checkout without check-in | Reject | No write | "No accepted check-in found for today." | Check in first |
| FS-15 | Duplicate offline event | Idempotent `alreadyAccepted` | Existing | Silent success | No |
| FS-16 | Offline event > 7 days | Reject | No write | "This offline record is too old to submit." | No |
| FS-17 | Offline event without presence evidence | Pending | `pending_review` | "Recorded. Pending review." | No |
| FS-18 | Site config changed since capture | Pending review | `needs_review` | "Site settings changed. Your record needs review." | No |
| FS-19 | Display offline / no challenge | Fail closed per D-05 | No write or pending | "Presence check unavailable. Contact your supervisor." | When online |
| FS-20 | Server/network transient | No decision | Local pending | "Saved. Will retry automatically." | Automatic |
| FS-21 | App Check failure (enforced) | Reject | No write | "App verification failed. Update the app." | After update |
| FS-22 | VPN with genuine location | Accept | Normal | — | — |
| FS-23 | Honest GPS drift at boundary | Boundary review per policy | Pending if ambiguous | "You are at the edge of the site. Confirming…" | Automatic re-read |

**[PROPOSED]** FS-22 is explicit: VPN must never be an automatic rejection. Only server-derived location/presence evidence may decide.

---

## 15. Deliverable 14 — Migration and Backward Compatibility

> **[PROPOSED]** Staged, version-gated, reversible. No big-bang cutover.

### 15.1 Stages

| Stage | Server | Rules | Client | Risk |
| --- | --- | --- | --- | --- |
| M0 — Shadow | Functions deployed, `attendanceCheckIn`/`CheckOut` accept and **log decisions without writing** | Unchanged | Unchanged | None |
| M1 — Dual write | Function writes authoritative fields; client still writes legacy fields | Unchanged | New client calls function; old client unchanged | Medium |
| M2 — Presence semantics | New fields authoritative; `checkInVerified` corrected to face-only | Add shape constraints for new fields | New client reads new fields | Medium |
| M3 — QR for PWA | PWA requires QR; native optional or required per D-02 | Unchanged | PWA enforces | Medium |
| M4 — Rules lockdown | Deny direct attendance writes | Rules deny owner create/update; keep admin read | Enforced minimum version | High if version gating fails |
| M5 — Cleanup | Legacy offline direct-write branches removed | Review create/update server-only | Offline path uses function | Low |

### 15.2 Version gating

- **[PROPOSED]** Add `minSupportedPolicyVersion` to `getAttendancePolicy`. Clients below the minimum show a blocking update screen.
- **[PROPOSED]** Rules lockdown only after telemetry shows ≥ 99% of active clients on M1+ for a defined window. **[OWNER DECISION]** define the window and the acceptable breakage budget.

### 15.3 Historical records

- Never rewrite `checkInVerified` / `checkOutVerified` historically.
- **[PROPOSED]** Reporting maps pre-migration rows to `legacy_unverified` in verification summaries while leaving raw values intact.
- **[OWNER DECISION]** Whether historical GPS-only rows should be flagged in payroll exports (D-04).

### 15.4 Offline queue compatibility

- Existing SQLite rows lack `isMocked`. They sync as `insufficient_evidence` → `pending_review`, not rejected. This preserves the employee's record while refusing silent verification.
- **[PROPOSED]** Bump the local queue schema additively; old rows read with null evidence.
- 7-day window preserved in M0–M3.

### 15.5 Rollback of data semantics

New fields are additive, so rollback means "stop reading them", not "migrate back". Historical values are never mutated, which makes rollback data-safe.

---

## 16. Deliverable 15 — Rollback and Recovery

| WP | Rollback action | Data safety |
| --- | --- | --- |
| WP-01 | Revert client release; server unaffected | No schema change |
| WP-02 | Stop reading new fields; keep writing them harmlessly | Additive only |
| WP-03 | Disable callables via remote flag; re-enable rules branches for legacy clients | Attendance docs untouched |
| WP-04 | Set `qrEnforced=false` per platform; PWA falls back to `pending_review`, never GPS-only accept | No data loss |
| WP-05 | Lower App Check to monitoring mode in console | No code change |
| WP-06 | Keep offline events local; disable server sync temporarily | Queue preserved |
| WP-07 | Disable anomaly alerts; audit log remains readable | Logs immutable |
| WP-08 | Test-only | — |

**Global kill switches [PROPOSED]:** `policy.enforceServerAcceptance`, `policy.qrRequired.pwa`, `policy.qrRequired.native`, `policy.appCheckEnforced`, `policy.offlineAutoAccept`. All server-read, remotely changeable, audit-logged.

**Recovery principles:** never delete attendance rows; never rewrite historical verification flags; replay from `attendance_decisions` if projections are rebuilt.

---

## 17. Work Packages

Complexity is expressed as **S / M / L / XL** with rationale. **No time estimates are given because repository evidence cannot support them.**

---

### WP-01 — Immediate Android/iOS Mock Detection

**Objective:** Stop positively mocked native fixes before submission and preserve the signal end-to-end.

**Affected modules [CONFIRMED paths]:**
- `lib/features/attendance/cubit/attendance_cubit.dart` (`PositionProvider` typedef `:35`; `_defaultPositionProvider` `:457-511`; `_getCurrentLocation` `:751-771`; check-in `:934+`; check-out `:1086+`)
- `lib/features/attendance/offline/offline_capture.dart` (`_resolveEligibleSite` `:568+`; `readingVerdict` usage `:619`)
- `lib/features/attendance/offline/offline_event.dart` (add `mocked`, `mockedSource`; class `:125`)
- `lib/features/attendance/view/attendance_tab.dart` (messages)
- `lib/l10n/*` (new strings)

**Proposed changes:**
1. Change `_getCurrentLocation()` to return a `LocationEvidence` including `isMocked` and its source.
2. Filter mocked readings **before** best-accuracy selection (`:507-510`).
3. Deny locally when every reading is mocked; show an explicit message.
4. Thread the flag through `AttendanceService.checkIn/checkOut` signatures (`attendance_service.dart:310-315`, `:425-430`) and offline capture.
5. Do **not** gate on `isMocked` alone for acceptance — server remains authoritative (WP-03).

**Backend requirements:** None in WP-01; the server must accept the new evidence envelope when WP-03 lands.

**Rules changes:** None.

**Data/schema impact:** Offline queue gains `mocked` + `mockedSource` (additive).

**Migration:** Old queued events have null evidence → pending review at sync.

**Security benefit:** Closes the Blue Map path on Android and the iOS simulator path on native.

**Residual risks:** Rooted/patched devices can lie; PWA unaffected; no server enforcement yet.

**Complexity:** **M** — localized but touches three layers and their tests.

**Acceptance criteria:** AC-01, AC-02, AC-03 (native portion), AC-11.

**Regression tests:** Existing attendance cubit/service tests; new mocked-position unit tests; offline capture tests with mocked readings.

**Dependencies:** None. Should ship first.

**Rollback:** Client-only revert.

---

### WP-02 — Verification Semantics and Evidence Model

**Objective:** Preserve face-verification meaning; introduce server-owned presence fields.

**Affected modules:**
- `lib/features/attendance/model/attendance_record.dart` (`:25-26`, `:68-75`, `:89-105`)
- `lib/features/attendance/service/attendance_service.dart` (`:177`, `:209`, `:377`, `:472`)
- `lib/features/attendance/offline/attendance_tx_store.dart` (`:85-127`)
- `lib/features/attendance/reports/model/report_builder.dart` (`:65-66`, `:168-169`)
- Admin/report views that summarize attendance

**Proposed changes:**
1. Set `checkInVerified` / `checkOutVerified` to **false** unless a real face check passed. **[OWNER DECISION]** D-01 confirms the schema meaning.
2. Add the §11.1 fields; mark them server-owned in code comments and rules shape.
3. Reject client attempts to set presence booleans (rules + server).
4. Reporting: add a verification dimension without changing existing totals.
5. Historical rows remain untouched.

**Backend requirements:** Server must write these fields; client must not.

**Rules changes:** Add `hasOnly` allowed-key constraints excluding presence fields from client writes; once WP-03 lands, remove client write entirely.

**Migration:** Additive; old rows read as `legacy_unverified`.

**Security benefit:** Removes the false claim that GPS-only attendance is face-verified; makes evidence auditable.

**Residual risks:** Reporting/payroll semantics change; needs owner sign-off.

**Complexity:** **M** — schema + reporting + admin consumers.

**Acceptance criteria:** AC-10, AC-15, AC-16.

**Tests:** Model round-trip; report snapshot tests; admin list rendering.

**Dependencies:** WP-01 (evidence fields), WP-03 (server writes).

**Rollback:** Stop displaying new fields; data remains valid.

---

### WP-03 — Trusted Attendance Backend

**Objective:** Move acceptance, geofence, authorization, transitions, and idempotency to Cloud Functions.

**Affected modules:** New `functions/` tree; client services `attendance_service.dart`, `attendance_cubit.dart`, `attendance_tx_store.dart`, `offline_sync.dart`; `firestore.rules`.

**Proposed changes:**
1. Create Cloud Functions project with shared validation lib (Haversine, policy, transitions).
2. Implement `attendanceCheckIn`, `attendanceCheckOut`, `decideAttendanceReview`.
3. Client switches to callables for online and review apply.
4. Rules deny direct attendance writes after version gating.
5. Preserve admin delete as an audited server operation.

**Backend requirements:** Blaze plan, Node runtime, region, service account, deployment pipeline, secrets. **[UNKNOWN]/[CONSOLE]**

**Rules changes:** Deny create/update/delete for clients; keep reads; keep site/user admin rules.

**Data impact:** §11.1 fields; `attendance_decisions`.

**Migration:** M0 shadow → M1 dual write → M4 lockdown (§15).

**Security benefit:** This is the core fix: server-authoritative acceptance; Direct Firestore forgery stops working.

**Residual risks:** Deployment/ops maturity; function latency; cold starts; cost; rollback complexity.

**Complexity:** **XL** — greenfield backend, new deployment surface, cross-cutting client changes.

**Acceptance criteria:** AC-08, AC-09, AC-10, AC-12, AC-14, AC-15.

**Tests:** Function unit tests with emulator; rules tests; integration tests for each transition; forged-payload tests.

**Dependencies:** WP-01 (evidence), WP-02 (field semantics).

**Rollback:** Remote flags + re-enable legacy rules branches.

---

### WP-04 — Dynamic QR Presence Verification

**Objective:** Add an independent, server-verified presence factor; make it mandatory for PWA.

**Affected modules:** New QR display screen (admin web/tablet), new camera/scanner in client (or manual code entry), `attendance_cubit`, new callables, rules for `qr_challenges`.

**Proposed changes:**
1. Implement `issueQrChallenge` + atomic redemption inside check-in/check-out.
2. Short TTL (45–60 s), rotation, one-time consumption.
3. Bind token to site + action + employee + device at redemption.
4. Enforce QR for PWA (D2). **[OWNER DECISION]** native policy (D-02).
5. Provide a display page reachable from the admin surface.
6. Audit every issue/consume/expire.

**Backend requirements:** QR callables, token ledger, rate limiting, anomaly signals.

**Rules changes:** `qr_challenges` server-only.

**Data impact:** `qr_challenges`, `qr_display_sessions`; evidence map fields.

**Migration:** Start with PWA-only enforcement; native optional until measured.

**Security benefit:** Independent presence factor; defeats remote-only spoofing for the PWA.

**Residual risks:** Screenshot relay within TTL; collusion; display device availability; operational friction.

**Complexity:** **L** — new UI + crypto-adjacent server logic + operational workflow.

**Acceptance criteria:** AC-04, AC-05, AC-06, AC-07, AC-19.

**Tests:** Expiry, replay, action mismatch, site mismatch, concurrent redemption race, display offline.

**Dependencies:** WP-03.

**Rollback:** Per-platform `qrRequired` flag; fall back to pending review, never GPS-only accept.

---

### WP-05 — App Check and Integrity

**Objective:** Raise the cost of modified clients without treating attestation as GPS proof.

**Affected modules:** `lib/main.dart` (`:43-54`), `android/`, `ios/`, console configuration.

**Proposed changes (strictly staged):**
1. **[CONSOLE]** Verify current enforcement and provider configuration.
2. Run in **monitoring** mode; collect metrics.
3. Register debug tokens securely (not in repo).
4. Verify release Play Integrity and DeviceCheck/App Attest behavior.
5. Measure legitimate coverage; investigate failures.
6. Enforce only with compatibility evidence.

**Backend requirements:** Verify App Check tokens in callables; record verdicts in `device_attestations`.

**Rules changes:** None (Firestore rules cannot inspect App Check).

**Data impact:** `device_attestations`.

**Migration:** Monitoring → enforcement; per-platform flags.

**Security benefit:** Blocks unsigned/modified clients from calling the backend.

**Residual risks:** Legitimate device failures; debug token leakage; attestation is not location proof.

**Complexity:** **M** — mostly operational + server verification.

**Acceptance criteria:** AC-17, AC-18.

**Tests:** Missing/invalid token; debug token; emulator; old OS versions.

**Dependencies:** WP-03.

**Rollback:** Console downgrade to monitoring.

---

### WP-06 — Offline Queue and Synchronization

**Objective:** Preserve 7-day offline capability while refusing silent verification.

**Affected modules:** `offline_capture.dart`, `offline_event.dart`, `offline_sync.dart`, `attendance_tx_store.dart`, `offline_policy.dart`, `offline_database.dart`, `attendance_review_service.dart`.

**Proposed changes:**
1. Store full evidence (mock flag, fix time, optional QR token).
2. Replace direct attendance writes with `submitOfflineAttendance`.
3. Apply explicit `presenceStatus` outcomes.
4. Preserve capture vs server receipt timestamps separately.
5. Keep 7-day window initially; **[OWNER DECISION]** later review (D-06).
6. Define replay/idempotency/conflict rules (§12.4).
7. **[PROPOSED]** Evaluate a pre-disconnection server challenge with explicit expiry handling.

**Backend requirements:** Batch callable; per-event outcomes; replay ledger.

**Rules changes:** Offline direct-create branch removed after migration.

**Data impact:** Additive queue columns; new attendance fields.

**Migration:** Old rows → pending review, not rejection.

**Security benefit:** Offline becomes auditable; no silent promotion to verified.

**Residual risks:** Employee friction; queue growth; clock dependence; local tampering remains possible before sync.

**Complexity:** **L** — concurrency, retries, migration, UI states.

**Acceptance criteria:** AC-11, AC-12, AC-13, AC-14, AC-18.

**Tests:** Replay, duplicate, 7-day boundary, stale site, conflict, denial classification, offline-to-online transition.

**Dependencies:** WP-03, WP-04 (QR token in offline evidence).

**Rollback:** Keep events local; disable auto-sync.

---

### WP-07 — Fraud Monitoring and Audit Trail

**Objective:** Make decisions explainable and abuses visible.

**Affected modules:** New `attendance_decisions`; admin views; reporting; notification/alert path.

**Proposed changes:**
1. Immutable decision log for every accept/reject/review.
2. Suspicious signals: repeated mock detections, same QR redeemed from divergent geohashes/IPs, impossible travel, boundary clustering, device churn.
3. Review queue with evidence panels.
4. Retention policy. **[OWNER DECISION]** duration + PII scope (D-07).
5. False-positive handling and appeal path.
6. Reuse/extend existing review UI rather than duplicating it.

**Backend requirements:** Log writer; scheduled anomaly job; admin queries.

**Rules changes:** Admin read; server write.

**Data impact:** `attendance_decisions`, optional `fraud_signals`.

**Migration:** Start logging before enforcement so baselines exist.

**Security benefit:** Detection and accountability beyond prevention.

**Residual risks:** Alert fatigue; false accusations; data retention/privacy.

**Complexity:** **M** — mostly UI + logging + queries.

**Acceptance criteria:** AC-19, AC-20.

**Tests:** Log completeness; anomaly triggers; review decision propagation.

**Dependencies:** WP-02, WP-03.

**Rollback:** Disable alerts; logs remain.

---

### WP-08 — Regression and Penetration Testing

**Objective:** Prove the controls and document residual risk.

**Test matrix:**

| Test | Expected |
| --- | --- |
| Blue Map reproduction | Rejected before submit and by server |
| Alternative mock app | Rejected (positive signal) |
| Mock provider / developer options | Rejected |
| Modified client forging booleans | Server ignores; accepted/rejected on evidence only |
| Direct Firestore attendance create | `permission-denied` |
| Direct callable misuse (other uid, forged deviceId) | Rejected |
| QR replay | Fails |
| QR expired | Fails |
| QR action mismatch | Fails |
| QR screenshot relay within TTL | Detected/review per policy; documented residual |
| Offline spoofed event | Pending review, never verified |
| Browser geolocation override | Server geofence + QR decide |
| VPN with genuine location | Accepted |
| Honest GPS drift | Boundary path works; recovery path clear |
| Auth expired / inactive / unbound | Correct denial messages |
| Duplicate submissions | Idempotent |
| Historical records | Read/report unchanged |

**Complexity:** **L** — device farm, instrumented builds, and manual scenarios.

**Dependencies:** WP-01…WP-07.

**Rollback:** Test-only.

---

### 17.1 Recommended Execution Order

```mermaid
flowchart LR
    A["WP-01<br/>Mock detection"] --> B["WP-02<br/>Semantics"]
    B --> C["WP-03<br/>Trusted backend"]
    C --> D["WP-04<br/>QR"]
    C --> E["WP-05<br/>App Check"]
    C --> F["WP-06<br/>Offline"]
    D --> F
    B --> G["WP-07<br/>Monitoring"]
    C --> G
    D --> H["WP-08<br/>Pen test"]
    E --> H
    F --> H
    G --> H
```

**Rationale:** WP-01 is cheap and closes the demonstrated attack on native. WP-02 must precede the backend so field semantics are fixed before code writes them. WP-03 is the load-bearing change. WP-04 and WP-06 are coupled through offline QR evidence. WP-08 is last by definition.

---

## 18. Acceptance Criteria

> No criterion below is currently satisfied. Status is **[NOT SATISFIED]** unless explicitly marked otherwise.

| ID | Criterion | Verification | Status |
| --- | --- | --- | --- |
| AC-01 | Blue Map cannot produce an accepted check-in | Manual WP-08 reproduction; server logs show rejection | **[NOT SATISFIED]** |
| AC-02 | Android mock fixes rejected before submission | Unit test with mocked `Position`; manual device | **[NOT SATISFIED]** |
| AC-03 | iOS native simulated fixes handled per platform signal | Simulator location test; native mapping test | **[NOT SATISFIED]** |
| AC-04 | PWA attendance requires a valid dynamic QR | PWA manual test without/with QR | **[NOT SATISFIED]** |
| AC-05 | Replayed consumed QR fails | Automated redemption race test | **[NOT SATISFIED]** |
| AC-06 | Expired QR fails | Clock-controlled function test | **[NOT SATISFIED]** |
| AC-07 | Check-in QR cannot authorize check-out | Action-binding test | **[NOT SATISFIED]** |
| AC-08 | Direct unauthorized Firestore attendance create fails | Rules emulator test | **[NOT SATISFIED]** |
| AC-09 | Forged coordinate cannot bypass server geofence | Function test with far coordinates | **[NOT SATISFIED]** |
| AC-10 | Client booleans cannot determine approval | Function test with `presenceVerified: true` in payload | **[NOT SATISFIED]** |
| AC-11 | Offline events without sufficient evidence stay pending/review | Queue + callable integration test | **[NOT SATISFIED]** |
| AC-12 | Duplicate submissions are idempotent | Same `clientEventId` twice | **[NOT SATISFIED]** |
| AC-13 | Legitimate VPN does not block attendance | Network-shape test with valid location | **[NOT SATISFIED]** |
| AC-14 | GPS drift/connectivity failures have a defined recovery path | Boundary + offline scenarios | **[NOT SATISFIED]** |
| AC-15 | Historical records and reporting remain compatible | Migration regression suite | **[NOT SATISFIED]** |
| AC-16 | `checkInVerified`/`checkOutVerified` mean face verification only | Code + data audit; new writes | **[NOT SATISFIED]** (currently violated: `:209,:377,:472`) |
| AC-17 | App Check enforcement does not break supported clients | Staged coverage report | **[NOT SATISFIED]** |
| AC-18 | Offline 7-day capability preserved | Scenario test at day 6 and day 8 | **[NOT SATISFIED]** |
| AC-19 | Every decision is auditable | `attendance_decisions` completeness check | **[NOT SATISFIED]** |
| AC-20 | Review outcomes propagate to attendance and reporting | Admin end-to-end test | **[NOT SATISFIED]** |

---

## 19. Owner Decisions Required

| ID | Decision | Why it matters | Default recommendation |
| --- | --- | --- | --- |
| D-01 | Confirm `checkInVerified`/`checkOutVerified` mean face verification only | Prevents silent semantic drift and false payroll assumptions | Yes, per Phase 0 schema comment (`attendance_record.dart:25-26`) |
| D-02 | QR on native too, or PWA-only | Consistency vs friction and cost | Start PWA-mandatory, native "phase 2 candidate" |
| D-03 | Payroll treatment of `pending_review` events | Directly affects pay | Exclude from straight-through payroll until accepted |
| D-04 | Flag historical GPS-only rows in payroll exports | Accuracy vs audit integrity | Flag in verification reporting, do not rewrite raw values |
| D-05 | Behavior when QR display is offline | Operational continuity vs assurance | Fail closed on PWA; allow short token grace |
| D-06 | Whether to keep or shorten the 7-day offline window | Employee experience vs fraud window | Keep 7 days initially |
| D-07 | Audit log retention and PII scope | Privacy/compliance | Minimum necessary; document retention |
| D-08 | Forced-update policy for old clients | Rules lockdown safety | Enforce minimum policy version before lockdown |
| D-09 | Accept residual risk of on-site QR relay/collusion | No software-only fix | Document and monitor |
| D-10 | Approve Cloud Functions budget/region/runtime | Prerequisite for WP-03 | Blaze, nearest region |
| D-11 | Whether admins may still delete attendance | Audit vs operational need | Server-only, soft-delete/audited |
| D-12 | Face verification: revive or formally retire | Determines `*Verified` semantics and UX | Decide before WP-02 ships |

---

## 20. Unresolved Assumptions and Unknowns

| # | Item | Label |
| --- | --- | --- |
| U-01 | Firebase project billing plan supports Cloud Functions and outbound network | **[UNKNOWN]/[CONSOLE]** |
| U-02 | App Check current enforcement and provider state | **[CONSOLE]** |
| U-03 | Play Integrity / App Attest project configuration and quotas | **[CONSOLE]** |
| U-04 | Whether any production clients are older than the audited commit | **[UNKNOWN]** |
| U-05 | Actual daily attendance volume and peak concurrency | **[UNKNOWN]** |
| U-06 | Whether payroll consumes Firestore directly or an export | **[UNKNOWN]** — reports are client-side (`report_builder.dart`) but downstream payroll is not in repo |
| U-07 | Whether admins use the review UI in production or act outside the app | **[UNKNOWN]** |
| U-08 | Site display hardware/network availability | **[UNKNOWN]** |
| U-09 | Legal/privacy constraints on retaining location evidence | **[UNKNOWN]** |
| U-10 | Whether iOS PWA users can install a native build instead | **[UNKNOWN]** |

---

## 21. Critical Technical Blockers

1. **No backend exists.** `functions/` and `cloudfunctions/` are absent; `firebase.json` has no `functions` section. WP-03 is greenfield and blocked on project/billing/runtime decisions.
2. **Rules cannot compute Haversine.** Authoritative geospatial math must live in Cloud Functions. Any design that tries to enforce distance in rules is invalid.
3. **Rules lockdown breaks admin review apply unless sequenced.** The current admin path writes attendance client-side (`firestore.rules:656`, `:854-873`). WP-03 must ship `decideAttendanceReview` before WP-03's rules change.
4. **PWA has no mock signal and no attestation.** Only server geofence + QR + audit can provide assurance; there is no browser capability to add.
5. **Offline events cannot be retroactively attested.** Old queued rows have no mock flag; the only honest outcome is pending review.
6. **Verification booleans are currently wrong in production data.** Correcting future writes does not fix history; reporting must distinguish legacy rows.
7. **App Check is activation-only in code with enforcement unknown.** Enforcement before coverage measurement risks locking out supported clients.

---

## 22. Deliverable 15 Addendum — Operational Rollback Runbook (Proposed)

1. Flip `policy.enforceServerAcceptance=false`.
2. Re-enable rules branches for the current client version (deploy prior rules revision).
3. Set `policy.qrRequired.pwa=false`; affected PWA punches route to `pending_review` (never GPS-only accept).
4. Downgrade App Check to monitoring in console.
5. Keep `attendance_decisions` and all logs; do not delete.
6. Verify: employee check-in/out, admin review, reports, offline sync.
7. Post-incident: compare decision logs to attendance rows for divergence.

---

## 23. Read-Only Compliance Statement

This Phase 1 assignment produced **exactly one** new file:

`D:\Default Project\Attendance-main\anti-spoofing-phase-1-implementation-plan.md`

No source, rules, configuration, schema, migration, dependency, or lockfile was modified. No formatter, generator, deploy, console change, commit, push, reset, stash, clean, or checkout was performed. The Phase 0 report was not altered. All pre-existing working-tree changes remain exactly as found at baseline `ios-pwa` / `59fbea70ff4b1df6d79b895a858265ab4fed5c12`.

**This document is a proposal. Implementation requires separate explicit owner authorization.**

---

*End of Phase 1 implementation plan.*
