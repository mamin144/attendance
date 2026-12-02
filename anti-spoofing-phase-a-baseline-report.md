# Attendance — Phase A Baseline Report (read-only discovery)

**Date:** 2026-11-11
**Scope:** evidence-based location reliability, Free Polygon Geofencing, security review, multi-platform readiness.
**Mode:** read-only. No source, test, or config file was changed. No production write, no rules deploy, no device run against production Firebase.
**Status:** **PASS WITH LIMITATIONS** (see §11)

This report records only what was read in the repository or measured on the local machine. Anything not verified is marked as unverified rather than assumed.

---

## 1. Environment baseline

| Item | Value | Evidence |
|---|---|---|
| Branch / HEAD | `ios-pwa` / `59fbea7` "fix localization from ltr" | `git status`, `git log -1` |
| Working tree | 61 porcelain entries (46 modified, rest untracked) — unchanged before and after this audit | `git status --porcelain` |
| Flutter / Dart | 3.47.6 / 3.13.5 | `flutter --version` |
| Android device | `Mi Note 10 Lite`, Android 12 (API 31), serial `aa997061` | `flutter devices` |
| Desktop | Windows host, Chrome 156, Edge 157 | `flutter devices` |
| iOS device | **none connected** | `flutter devices` |
| `adb` | not on `PATH` | shell probe |
| Firebase surface | hosting (`build/web`) + `firestore.rules` only; **no `functions/`, no emulators section** | `firebase.json` |
| Platforms present | `android/`, `ios/`, `web/`, `lib/`, `test/` | directory listing |

**Consequence:** any claim about native iOS behaviour, or about device-measured GPS behaviour of the *real* app, cannot be made in this phase. Both are listed as blocked in §10.

---

## 2. What already exists (do not rebuild from a naive baseline)

The plan's assumptions must be re-based on this, because circle geofencing with accuracy awareness already ships.

| Concern | Current implementation | Evidence |
|---|---|---|
| Online fix acquisition | up to 5 reads, 700 ms apart, 10 s window, 6 s per-read timeout, early exit once ≥2 fixes converge **and** the latest accuracy ≤ 15 m | `attendance_cubit.dart:464-525` |
| Batch trust gate | any positively-mocked reading rejects the whole batch; unusable readings discarded; best accepted fix selected | `attendance_cubit.dart:513-523`, `location/location_trust.dart` |
| Geofence geometry | circle, three-way verdict: `inside` if `d + a ≤ R`; `outside` if `d − a > R` **and** `a ≤ 50`; else `boundary`; null accuracy degrades to distance-only | `sites/model/site_match.dart:58-81` |
| Verdict → outcome | `inside` proceeds; `boundary` → `SiteBoundaryException` ("move closer"); `outside` → `OutsideSiteRangeException` | `attendance_service.dart:129-145`, `sites/service/site_service.dart:46-79` |
| Persisted evidence (online) | `checkInLocation`, `checkInSiteId/Name`, `distanceFromOffice`, `checkInVerified: false` — **accuracy is not persisted** | `attendance_service.dart:404-421` |
| Offline capture policy | 3 readings per attempt, 20 s per read, spread ≤ 75 m, accuracy ≤ 50 m to reject, convergence gate applied to every outcome | `offline/offline_capture.dart:288`, `:59-160` |
| Offline freshness | ≤24 h fresh, ≤7 d stale (→ `NEEDS_REVIEW`), >7 d deny; missing/empty sites deny | `offline/offline_policy.dart:19-22` |
| Site cache | replace-all inside a transaction; a non-empty fetch with 0 valid rows yields `invalidData` and never wipes the cache | `site_cache_store.dart:81`, `offline_bootstrap.dart:230-242` |
| Admin site CRUD | writes only `name/lat/lng/radiusMeters`; list bounded at 100; no numeric radius cap | `sites/service/site_service.dart:132-163`, `site_model.dart:158-166` |
| Map picker | OpenStreetMap tiles, tap-to-drop **single pin**, 15 s current-position shortcut | `sites/view/site_map_picker.dart` |
| Polygon support | **none anywhere** — no `polygon`, no point-in-polygon helper, no geo dependency | grep over `*.dart` |

So "Free Polygon Geofencing" is additive work on top of a working circle implementation, not a replacement of a distance-only check.

---

## 3. Confirmed gaps

Each item is stated with the exact evidence and the smallest honest consequence. None of these is a production incident; they are design and auditability gaps.

### G-1 — No numeric radius cap exists (plan assumption is wrong)
`radiusMeters > 0` is the only bound: `firestore.rules:168`, `site_model.dart:163`, `offline_bootstrap.dart:268`. A 10 km site is valid and would pass every check. The plan's phrase "current radius cap" refers to something that is **not implemented**; it must be written as a gap, not preserved as an existing control.

### G-2 — No fix-age validation anywhere in the attendance path
`Position.timestamp` is never read for staleness (grep over `lib/features/attendance`). A fix produced minutes ago is accepted exactly like a fresh one. On Web this cannot be mitigated by request options: geolocator 9.0.2 maps only `enableHighAccuracy`/`timeout` to the browser API and exposes **no `maximumAge`**, so the browser may serve a cached fix.

Note for design: `Position.timestamp` is device-supplied. It can support a plausibility check, not proof.

### G-3 — The accuracy that decided the verdict is thrown away
`resolveNearestSite(..., accuracy:)` drives `rangeVerdict`, but the written record carries only `distanceFromOffice` (`attendance_service.dart:412-421`). A later reviewer cannot reconstruct why a `boundary` or `inside` outcome occurred, and cannot compare the decision with the fix quality. This is the concrete evidence gap behind the retention/audit decisions (D-21/D-35).

### G-4 — Online attendance create has no field allowlist and no location-type requirement
`attendanceCreateOk()` (`firestore.rules:265-277`) checks `userId is string`, `date`, `createdAt == request.time`, `checkOutTime == null`, `status`, `checkInVerified is bool`, `checkInTime` skew, day bucket. It does **not** require `checkInLocation is latlng`, and it has no `keys().hasOnly(...)`. The offline branch does both (`:351-368`).

Consequence: on the online path a client can write a record with any extra fields, or with no location at all, and the rules accept it. Adding `accuracyMeters` is therefore currently *possible without a rules change* — which is exactly why it must be specified now, before R-0 (`hasOnly`) lands and freezes the shape.

### G-5 — Ownership binding is present; the provenance marker is not
Correction to an earlier working note: non-admin creates *are* bound — `allow create` requires `isAdmin() || (requesterIsBound() && userId == requesterUid())` (`firestore.rules:650-653`), and update is bound the same way (`:663-666`). What the *inner* function lacks is the uid check, which the outer guard supplies.

What is genuinely missing is provenance: `origin` is only ever `'offline'` (`offlineOriginOk()`, `:310-313`), and review-apply *requires* it (`:502`). An admin-created record is therefore indistinguishable from an employee-created one. That is the substance of D-24/G-07: the fix is a `manual_admin` (or equivalent) audited path, not simply deleting a condition.

### G-6 — Mock detection is Android-only
`location_trust.dart` reports a positive mock only when the platform supplies the Android mock flag. On Web and iOS the signal is `signalUnavailable` and the reading is **accepted**. This is correct behaviour for the platform, but it means the product must never claim mock detection on Web/iOS, and a "spoofing prevented" claim would be false everywhere: the flag is OS-reported and can be absent on a modified device.

### G-7 — Geofencing is enforced client-side only
There is no `functions/` directory and Firestore rules cannot compute a haversine distance between `latlng` values. Rules validate shape and time, never "inside a site". A modified client can write any coordinate it likes. Every accuracy/boundary guarantee in this codebase is a *good-client* guarantee.

This is the single most important structural fact for the anti-spoofing framing, and it should appear in the owner-facing text.

### G-8 — No background capture on either native platform
Android manifest declares only `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `INTERNET`, `CAMERA` — no background location, no foreground-service declaration (`android/app/src/main/AndroidManifest.xml:3-10`). iOS declares `NSLocationWhenInUseUsageDescription` **and** `NSLocationAlwaysAndWhenInUseUsageDescription` but no `UIBackgroundModes` (`ios/Runner/Info.plist:49-53`).

Two consequences: capture is foreground-only by design (fine, but state it), and the iOS plist asks for a permission the app never exercises — a metadata inconsistency worth cleaning at the next iOS release, not now.

### G-9 — Web carries no App Check attestation
`main.dart:43-54` activates App Check with Android and Apple providers only; there is no `webProvider`/reCAPTCHA anywhere in `lib/`. On Web the activation throws and the failure is swallowed by design, so Web traffic carries no token. The code comment states console enforcement is currently OFF.

Consequence: a future "enable App Check enforcement" step (D-16) will break Web unless a web provider is added first. Also note profile builds use `AndroidProvider.debug`, since the guard is `kReleaseMode`.

### G-10 — Per-read timeout is a Dart-side timeout
`Geolocator.getCurrentPosition(...).timeout(timeout)` (`attendance_cubit.dart:481-483`) and the offline equivalent bound the *await*, not the platform request. On Web the underlying `getCurrentPosition` may keep running. This does not corrupt results (a late fix is never awaited), but the "6 s" figure is a caller-side budget, not a cancellation.

### G-11 — Boundary policy is applied inconsistently outside attendance
Attendance shows an "edge" notice (`SiteBoundaryException`), while overtime rejects anything not `inside` (`overtime/overtime_cubit.dart:69,94`). If polygon/accuracy policy is generalised, this divergence must be decided explicitly rather than inherited.

### G-12 — Pre-existing widget-test failures weaken the regression gate
`flutter test test/attendance test/sites` → **~509 tests, 44 failures**, all the same root cause: `AppLocalizations.of(context)!` is null inside widget tests (first failure site `sites/view/admin_sites_view.dart:51`). Failing files: `offline_login_view_test.dart`, `reports_view_test.dart`, `tracking_view_test.dart`, `admin_sites_view_test.dart`. Full log: `%TEMP%\emg_test_baseline.txt`.

These are unrelated to location work but they mean "all tests pass" cannot be used as the acceptance gate unless they are fixed or the baseline is frozen as a comparison set.

---

## 4. Per-platform capability matrix

"Best-effort" means the platform can report the condition but the report is not tamper-proof.

| Capability | Android native | iOS native | Web / PWA (desktop) | iPhone Safari |
|---|---|---|---|---|
| Foreground fix | yes | yes | yes (secure context + gesture) | yes (secure context + gesture) |
| Accuracy value | OS-reported | OS-reported | browser-reported | browser-reported |
| Mock/fake-GPS signal | Android flag (best-effort) | **unavailable** | **unavailable** | **unavailable** |
| Fix-age control | not implemented | not implemented | **not implementable under geolocator 9** (`maximumAge` absent) | same |
| Requested accuracy | `LocationAccuracy.high` (a hint) | same | `enableHighAccuracy` from the hint | same |
| Background capture | no | no | no (tab suspension) | no |
| App Check | Play Integrity (release) | DeviceCheck (release) | **none** | **none** |
| Permission API quirk | normal | normal | normal | Permissions API absent; code already degrades (`attendance_cubit.dart:530-540`) |

Anything in this matrix that a stakeholder would read as "spoofing is prevented" is false on three of the four columns.

---

## 5. Security review snapshot (read-only)

**Holds today**

- Server time is authoritative for check-in/out: `createdAt == request.time`, `withinServerSkew` (−5 min/+2 min), day bucket pinned by `attendanceDayOk()` (`firestore.rules:247-277`).
- Check-out cannot move check-in fields or re-check-out: `affectedKeys().hasOnly([...])` (`:283-296`).
- Offline events are stricter than online: uid bound, `checkInLocation is latlng`, `checkInSiteId/Name` required, event-time window, origin marker (`:351-368`).
- Sites: admin-only writes, `hasOnly` allowlist, immutable `createdBy/createdAt`, hard delete forbidden; deactivation is the only removal (`:611-633`).
- Review-apply is admin-gated and key-allowlisted (`:498-524`, `:559-579`).
- No server surface to attack: no Functions, rules-only.

**Open**

- G-4: online create is shape-permissive (no `hasOnly`, no `latlng` requirement).
- G-5: no `manual_admin` provenance for admin-created records; `origin` is `'offline'`-only.
- G-7: geofence is client-side; rules cannot verify proximity.
- G-9: no Web attestation; enforcement would break Web.
- G-1: no upper radius bound, so a mis-entered site silently widens the fence.
- G-3: the evidence needed to audit a proximity decision is not stored.

None of these is exploitable *by an ordinary employee using the shipped app*. All of them are reachable by a modified client, which is the threat model the anti-spoofing work targets.

---

## 6. What the polygon work must decide (design inputs, not decisions)

1. **Geometry semantics.** Point-in-polygon is exact, so the accuracy-aware three-way verdict has no natural analogue. Options: distance-to-boundary with an accuracy band (keeps the current UX), or vertex/edge tolerance in metres. This is a decision, not a default.
2. **Accuracy band width.** Reusing 50 m keeps parity with the circle; a different value needs justification.
3. **Boundary UX.** Keep "you are on the edge, move closer", or allow submission with a review flag.
4. **Cache and schema.** `CachedSite` is a flat row with `radiusMeters`; polygons need a vertices list in both the Firestore document and SQLite. This touches D-19b + D-30 and cannot be done before them.
5. **Rules.** `validSiteData()` (`:160-170`) has a `hasOnly` allowlist — adding a `vertices` field is a rules change and therefore a separate owner approval.
6. **Compatibility.** Existing sites must keep working as circles; a site is either a circle or a polygon, never an ambiguous mix.

---

## 7. Gate status

| Gate | State | What it blocks |
|---|---|---|
| U-01 → D-10 | open | any change to the attendance flow or capture semantics |
| D-13 / D-14 | open | server-side enforcement design, callable path |
| D-19b + D-30 (jointly) | open | offline/write schema, including polygon vertices and accuracy fields |
| R-0 (`hasOnly` on attendance) | **direction approved, not authorised** | server-owned fields; also freezes the record shape |
| D-21 / D-35 | open | evidence retention, personal-data scope, deletion |
| D-24 | open | admin create-for-other provenance |

Phase C (decision design) can start; Phase D (implementation) cannot.

---

## 8. Phase B proposal — measurement that writes nothing to production

Goal: replace assumptions about fix quality with local measurements, without touching production.

1. **Pure-geometry harness.** Unit-level: feed recorded coordinate/accuracy tuples into `SiteMatch.rangeVerdict` and the offline verdict, and report the inside/boundary/outside distribution. No network, no Firebase.
2. **Debug-only diagnostic screen (or `flutter test` integration)** that captures fixes through the same `PositionProvider` seam and displays accuracy, fix age, spread and verdict — never calling `AttendanceService`, never writing to Firestore.
3. **Web staleness probe.** In the browser, request a position twice with a gap and record whether the second fix's `timestamp` is older than the request; this produces evidence for G-2 that no code change can currently produce.
4. **Rules replay on the emulator** (only if the owner authorises an emulator start; it is local, not production) to prove G-4's permissiveness with a synthetic, clearly-labelled test project.

Every item above is non-production by construction. Item 4 needs an explicit go-ahead because it starts a local Firebase emulator, even though it writes nothing remote.

---

## 9. Questions the owner must answer before Phase C

1. **Accuracy target.** Is 15 m the intended "good fix" threshold, or a convenience value? It currently only affects early exit, not acceptance.
2. **Valid-reading definition.** Should a reading be rejected on fix age (seconds), on accuracy (metres), or on both? What numbers?
3. **Boundary tolerance.** Keep the "edge notice", or accept-with-review? For circles and for polygons.
4. **Radius cap.** What is the maximum allowed `radiusMeters` (and maximum polygon area/perimeter)? This does not exist today.
5. **Evidence fields.** Should `accuracyMeters`, verdict, and a fix-age figure be persisted on the record (requires rules work under R-0)?
6. **Test baseline.** Are the ~44 pre-existing localization failures in scope for this engagement, or frozen as a known baseline?

---

## 10. Blocked work (and why)

| Blocked | Reason |
|---|---|
| Measuring the real app against production Firebase | would write to / reach production; out of bounds |
| Native iOS testing | no iPhone or iOS simulator confirmed connected |
| Device shell/logcat inspection | `adb` not on `PATH` |
| Capture-behaviour changes | gated on U-01 → D-10, then D-13/D-14 |
| Polygon schema + cache changes | gated on D-19b + D-30 |
| Rules / Functions / Console changes | require separate owner authorisation; R-0 approved in direction only |
| Retention and deletion work | gated on D-21 / D-35 |
| Fixing the 44 widget-test failures | pre-existing, out of current scope until the owner says otherwise |

---

## 11. Status

**PASS WITH LIMITATIONS**

Phase A (read-only discovery) is complete and evidence-backed: the existing circle geofencing, accuracy verdict, batch trust gate, offline policy, cache behaviour, rules guards, and per-platform capability gaps are documented with file:line citations. Two working assumptions were corrected by evidence — there is no radius cap, and the "no ownership binding" note was imprecise (the binding exists; provenance is what is missing).

The limitations are structural, not incidental: no native iOS device, no production-safe measurement of the shipped app, and every implementation step gated behind open owner decisions. No file was changed except this report.
