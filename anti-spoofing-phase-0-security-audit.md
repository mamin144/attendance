# Phase 0 — GPS Anti-Spoofing Security Audit

**Project:** Attendance (`com.example.attendance`)
**Document type:** Read-only security audit, Phase 0 (assessment only — no remediation executed)
**Audit date:** 2026-11-11
**Auditor:** Automated security review (evidence-based, source + installed dependency inspection)
**Incident status:** **CONFIRMED** — a real successful spoofed check-in occurred. This is not a hypothetical.

---

## 0. Document Control

| Field | Value |
|---|---|
| Branch audited | `ios-pwa` |
| Commit (HEAD) | `59fbea70ff4b1df6d79b895a858265ab4fed5c12` |
| Working tree | Pre-existing uncommitted changes present at audit start; **not touched by this audit** |
| Files changed by this audit | **One** — this report only |
| Source changes | **None** |
| Config/rule/schema changes | **None** |
| Dependency changes | **None** |
| Git state changes | **None** (no commit, stash, checkout, reset, merge, rebase) |
| Scope | Android, iOS native, Web/PWA, Firestore rules, offline queue/replay, device binding, attestation, fraud reporting |
| Out of scope | Cloud Console configuration values not present in the repo; runtime Firestore data; HR disciplinary policy |

### Status label legend

| Label | Meaning |
|---|---|
| **VERIFIED** | Confirmed directly from source, installed package code, or repository configuration. |
| **PARTIALLY VERIFIED** | Supported by code, but the authoritative value lives outside the repo (e.g., Firebase Console, runtime state) |
| **NOT IMPLEMENTED** | The control does not exist anywhere in the reviewed code. |
| **UNABLE TO VERIFY** | Cannot be determined from the available evidence. |

**Important epistemic rule applied throughout:** a recommendation is never written as if it already exists. Play Integrity, App Attest, DeviceCheck, and IP geolocation do **not** prove that a GPS coordinate corresponds to a physical place, and are not treated as proof here.

---

## 1. Executive Summary

The Attendance app decides whether an employee is physically inside a site **entirely on the employee's device**, using coordinates supplied by the same device. It then writes those coordinates — and a hardcoded `checkInVerified: true` — directly to Firestore. The Firestore security rules validate the *shape* of the document (types, clock window, ownership, day bucket) but **never validate the coordinates against the site geofence**. There is no backend function, no server-side distance check, and no independent presence factor.

Separately, the Android location stack *does* tell the app when a fix came from a mock-location provider. The app **discards that signal**. The `Position.isMocked` boolean is populated by `geolocator_android` from `Location.isMock()` / `Location.isFromMockProvider()`, but the app's position pipeline keeps only latitude, longitude, and accuracy, and never reads `isMocked` anywhere in `lib/`.

The confirmed Blue Map incident is therefore explained by a one-line omission in the app plus a missing server-side boundary — not by an exotic attack. A user enabled Developer Options → *Select mock location app* → Blue Map, injected `30.0507, 31.2489`, and the app accepted the check-in because it never asked the OS whether the fix was mocked and never asked a trusted server whether the point was inside the site.

### Headline results

| ID | Severity | Finding | Status |
|---|---|---|---|
| F-01 | **CRITICAL** | Mock-location flag is available but never read; Blue Map check-in accepted | **VERIFIED** |
| F-02 | **CRITICAL** | Online GPS-only path hardcodes `checkInVerified: true` (false integrity claim) | **VERIFIED** |
| F-03 | **CRITICAL** | No server-side geofence; client coordinates are trusted for the attendance decision | **VERIFIED** |
| F-04 | **HIGH** | Firestore rules do not require `checkInLocation` at all on create | **VERIFIED** |
| F-05 | **HIGH** | App Check enforcement is OFF; activation failure is non-fatal | **PARTIALLY VERIFIED** (console state) |
| F-06 | **HIGH** | Geofence decision exists only client-side; a modified client writes in-range points directly | **VERIFIED** |
| F-07 | **HIGH** | Offline capture carries no mock flag; sync `needsReview` rules ignore spoof indicators | **VERIFIED** |
| F-08 | **HIGH** | No binding between an attestation verdict and the location fix actually used | **NOT IMPLEMENTED** |
| F-09 | **MEDIUM** | NTP clock guard fails OPEN when unreachable | **VERIFIED** |
| F-10 | **MEDIUM** | Device-binding guard fails OPEN when the check is unavailable | **VERIFIED** |
| F-11 | **MEDIUM** | Device identity is `ANDROID_ID` / `identifierForVendor` / browser ID — not hardware attestation | **VERIFIED** |
| F-12 | **MEDIUM** | No continuous or background presence verification; anomaly detection is not write-time | **VERIFIED** |
| F-13 | **MEDIUM** | Web/PWA path hardcodes `isMocked: false` in the plugin — impossible to detect mock fixes in browser | **VERIFIED** |
| F-14 | **MEDIUM** | Review-request rules accept any in-range lat/lng and omit `accuracy`; admin approval has no proximity check | **VERIFIED** |
| F-15 | **MEDIUM** | Fraud detection is admin-triggered, client-side, non-persistent; only duplicates and >300 km/h travel | **VERIFIED** |
| F-16 | **LOW** | No root/jailbreak/tamper or emulator detection | **NOT IMPLEMENTED** |
| F-17 | **LOW** | `distanceFromOffice` is a client-computed, client-written value, never server-derived | **VERIFIED** |
| F-18 | **INFO** | No independent presence factor (QR / BLE / NFC / on-site network) | **NOT IMPLEMENTED** |
| F-19 | **INFO** | Debug App Check provider active in non-release builds; debug token unregistered | **PARTIALLY VERIFIED** |

---

## 2. Scope and Method

### 2.1 In scope

- Android location acquisition, manifest declarations, native entry point, mock-provider behavior.
- iOS native location acquisition and simulated-location mapping.
- Web/PWA geolocation and the Firebase Hosting delivery path.
- Online check-in / check-out write path.
- Offline capture, local queue, replay/sync, and review submission.
- Firestore security rules for attendance and review requests.
- Device binding and session restoration.
- Firebase App Check activation and the absence/presence of enforcement.
- Existing fraud/anomaly detection and reporting.
- Presence-verification alternatives (QR, BLE, NFC, network).
- Privacy, operational, and disciplinary risk.

### 2.2 Method

1. Read the repository at the pinned commit and recorded the pre-existing dirty tree.
2. Read the **installed** plugin versions from the local Pub cache, not online documentation.
3. Traced the exact call path from the UI action to the Firestore write.
4. Compared the client's trust claims against what the security rules actually enforce.
5. Searched the entire `lib/` tree for any use of mock-location, attestation, root, or anomaly signals.
6. Verified that no backend code path exists in the repository.

### 2.3 Dependency ground truth (installed, not aspirational)

| Package | Version | Role |
|---|---|---|
| `geolocator` | 9.0.2 | Public location API |
| `geolocator_android` | 4.6.2 | Android implementation; populates `is_mocked` |
| `geolocator_apple` | 2.3.13 | iOS implementation; maps `isSimulatedBySoftware` |
| `geolocator_platform_interface` | 4.2.6 | Declares `Position.isMocked` |
| `geolocator_web` | 2.2.1 | Browser implementation; hardcodes `isMocked: false` |
| `firebase_app_check` | present | Attestation activation only |

### 2.4 What was not available

- Firebase Console state (App Check enforcement, provider registration, quotas).
- Runtime Firestore documents from the incident.
- The Blue Map APK or the device's logs.
- Any server-side code — none exists in the repository.

Where these matter, the finding is marked **PARTIALLY VERIFIED** and the missing evidence is stated.

---

## 3. Audit Baseline Verification

| Check | Result |
|---|---|
| `git rev-parse HEAD` | `59fbea70ff4b1df6d79b895a858265ab4fed5c12` — matches pre-audit baseline |
| Pre-existing modified files | Unchanged set (attendance, auth, chat, tasks, tickets, l10n, `firestore.rules`, `pubspec.*`, tests) |
| Pre-existing staged deletion | `android/.kotlin/sessions/kotlin-compiler-6520483899138175489.salive` — untouched |
| Pre-existing untracked | `b4.txt`, `lib/features/leave/`, `lib/features/overtime/` — untouched |
| Audit-created files | `anti-spoofing-phase-0-security-audit.md` (this file) only |

No formatter, code generator, build, test, or dependency command was run as part of the audit.

---

## 4. System Architecture and Trust Boundary

### 4.1 Observed architecture

```
Employee device (Android / iOS native / Web PWA)
  │
  │  1. OS / browser returns a Position {lat, lng, accuracy, isMocked?}
  │  2. App resolves nearest site LOCALLY  (resolveNearestSite)
  │  3. App decides inside / boundary / outside LOCALLY
  │  4. App builds AttendanceRecord and sets checkInVerified = true
  │  5. App writes directly to Firestore  (ref.set / transaction)
  │
  ▼
Firestore (project attendance-c4f81)
  │  Security rules validate: types, ownership, day bucket, clock window,
  │  allowed keys, offline window. They DO NOT validate coordinates.
  ▼
Admin UI (client-side reports, review approval)
```

### 4.2 Trust boundary conclusion

**There is no server-side trust boundary for location.** The only enforcing server component is Firestore Security Rules, and those rules contain no geospatial predicate. Every meaningful presence decision is made in code the employee controls.

### 4.3 Delivery paths (both exist)

| Path | Evidence | Consequence |
|---|---|---|
| Android native APK | `android/app/src/main/AndroidManifest.xml`, `MainActivity.kt` | Mock flag available but unused |
| iOS native | `ios/Runner/Info.plist` with `NSLocationWhenInUseUsageDescription` | Simulated-location flag available but unused |
| Web/PWA | `firebase.json` → `"public": "build/web"` on Firebase Hosting | Mock flag impossible (`isMocked: false` hardcoded) |

---

## 5. Android Location Acquisition Path

### 5.1 Manifest

`android/app/src/main/AndroidManifest.xml`:

- L3 `INTERNET`
- L6 `ACCESS_FINE_LOCATION`
- L7 `ACCESS_COARSE_LOCATION`
- L10 `CAMERA`

**Absent:** background location, foreground service, activity recognition, any mock-location detection permission or service, root/tamper detection library.

### 5.2 Native entry point

`android/app/src/main/kotlin/com/example/attendance/MainActivity.kt` is 5 lines:

```kotlin
package com.example.attendance
import io.flutter.embedding.android.FlutterActivity
class MainActivity : FlutterActivity()
```

There is no native code that inspects `Location.isFromMockProvider()`, no `Settings.Secure.ALLOW_MOCK_LOCATION` check, no `AppOpsManager` mock-app inspection, and no platform channel exposing device integrity. The only location API in use is the Dart `geolocator` plugin.

### 5.3 What the plugin actually provides

`geolocator_android-4.6.2/android/src/main/java/com/baseflow/geolocator/location/LocationMapper.java`:

- L20 — `position.put("is_mocked", isMocked(location));`
- L62–L67 — `private static boolean isMocked(Location location)` → `location.isMock()` (API ≥ 31) or `location.isFromMockProvider()` (older).

This is exactly the Android 12 / API 31 environment of the confirmed incident. The OS was already reporting the mock state to the app; the app simply did not ask.

---

## 6. iOS Location Acquisition Path

`ios/Runner/Info.plist` declares:

- L50 `NSLocationWhenInUseUsageDescription`
- L52 `NSLocationAlwaysAndWhenInUseUsageDescription`
- L56 `NSCameraUsageDescription`

`geolocator_apple-2.3.13/darwin/geolocator_apple/Sources/geolocator_apple/Utils/LocationMapper.m`:

- L68 — `[locationMap setObject:@(location.sourceInformation.isSimulatedBySoftware) forKey:@"is_mocked"];`

So iOS also surfaces simulated-location information to Dart through the same `Position.isMocked` field. The app ignores it identically on both platforms.

**iOS-specific gap:** `isSimulatedBySoftware` catches Xcode simulator location and Developer Mode simulated location, but not every jailbreak-level location hook. This is a limitation of the signal, not a reason to ignore it.

---

## 7. Web / PWA Location Acquisition Path

`geolocator_web-2.2.1/lib/src/utils.dart`:

- L28 — `isMocked: false,`

This is a hardcoded constant, not a browser-derived value. Browsers do not expose a standard "this geolocation is mocked" signal. Consequences:

1. The PWA can never detect a spoofed fix through `Position.isMocked`.
2. A desktop browser with DevTools sensor emulation, a browser extension that overrides `navigator.geolocation`, or a rooted device with a system-level hook will produce plausible coordinates.
3. `firebase.json` serves the same app from `build/web`, so this is a **production** path, not a test-only path.

Any anti-spoofing design that relies solely on a client-side boolean is therefore structurally incomplete for the PWA.

---

## 8. Mock-Location Detection Capability — Ground Truth

| Platform | Signal available from plugin | App reads it? | Result |
|---|---|---|---|
| Android 12 / API 31 | `Position.isMocked` ← `Location.isMock()` | **No** | Spoof accepted |
| Android < 31 | `Position.isMocked` ← `Location.isFromMockProvider()` | **No** | Spoof accepted |
| iOS | `Position.isMocked` ← `sourceInformation.isSimulatedBySoftware` | **No** | Simulator spoof accepted |
| Web | Always `false` (hardcoded) | Cannot | No signal exists |

Repository search for `isMocked|isMock|isFromMockProvider` across `lib/` returns **zero** hits related to location. The only matches in the codebase are `checkInVerified` / `checkOutVerified`.

---

## 9. Client-Side Geofence Validation Logic

### 9.1 Position pipeline

`lib/features/attendance/cubit/attendance_cubit.dart:457–512` — `_defaultPositionProvider()`:

- Takes up to 5 readings, 700 ms apart, inside a 10 s window (L458–461).
- Calls `Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high)` (L474–476).
- Keeps only the `Position` objects (L482).
- Chooses the best fix by **accuracy only** (L507–511).

No line inspects `fix.isMocked`. Even if it did, the method signature only returns a `Position`, so a caller could check it — but the caller does not.

### 9.2 Authoritative validation

`lib/features/attendance/service/attendance_service.dart`:

- L116–L133 `resolveNearestSite(GeoPoint location, {double? accuracy})` → calls `previewNearestSite`, then throws on `boundary` or `outside`.
- L325 — the check-in path calls `resolveNearestSite(location, accuracy: accuracy)`.

The function accepts only latitude/longitude (inside a `GeoPoint`) and accuracy. **There is no parameter for `isMocked`, no provenance object, and no device-integrity verdict.**

### 9.3 Verdict math

`lib/features/attendance/sites/model/site_match.dart:26–91` — accuracy-aware verdict:

- Inside when the accuracy circle is fully within the radius.
- Boundary when it straddles.
- Outside when confidently beyond radius; null accuracy degrades to the legacy distance-only rule (L38–43).

This logic is sound for honest GPS error. It is **irrelevant against a spoofed fix**, because the spoofed fix reports a normal, small accuracy value.

---

## 10. Online Attendance Write Path

### 10.1 Check-in sequence

`attendance_service.dart` `checkIn`:

1. L320 `await ensureClockSane();`
2. L323 `await ensureSessionStillBound(user.uid);`
3. L325 `resolveNearestSite(location, accuracy: accuracy)`
4. L332 `if (_requirePhoto)` — **`_requirePhoto = false` at L43**, so the photo/face branch is skipped in production.
5. L364–L380 builds `AttendanceRecord` with L377 `checkInVerified: true`.
6. L391 `ref.set(checkInWriteMap(record), SetOptions(merge: true))`.
7. L187–L191 `checkInWriteMap` overrides `checkInTime` and `createdAt` with `FieldValue.serverTimestamp()`.

### 10.2 Check-out sequence

L198–L210 `checkOutWriteMap` includes L209 `'checkOutVerified': true`. L472 writes the same value on the check-out path. There is no verification step between the GPS fix and that constant.

### 10.3 Why this matters

`AttendanceRecord` documents these fields as "Face verification passed for check-in/out" (`lib/features/attendance/model/attendance_record.dart:25–26`). In the active GPS-only configuration:

- No face check runs (`_requirePhoto = false`).
- No mock check runs.
- No server check runs.

Yet the record is stamped `checkInVerified: true`. This is an **evidence-integrity defect independent of the spoofing defect**: downstream admins and reports read that flag as a verification claim that did not happen. Note the inconsistency: the offline writer is honest and writes `false` (`lib/features/attendance/offline/attendance_tx_store.dart:102–103`), while the online writer claims `true`.

---

## 11. Offline Capture, Queue, and Sync Path

### 11.1 Capture

`lib/features/attendance/offline/offline_capture.dart`:

- Accuracy-aware `readingVerdict` / `readingsConverged`.
- `maxAccuracyForOutsideRejectMeters = 50.0`.
- Bounded readings (≤3).
- This is still a **client-side** decision and still ignores `Position.isMocked`.

### 11.2 Local event schema

`lib/features/attendance/offline/offline_event.dart`:

- L139 latitude, L143 `double? accuracy`.
- L421–L426 serialized fields include `latitude`, `longitude`, `accuracy`.
- **No `isMocked`, no device-integrity flag, no attestation token.**
- L493 `toAttendanceFields()` includes `latitude` (L500) and `accuracy` (L502) but no provenance.

### 11.3 Sync / replay

`lib/features/attendance/offline/offline_sync.dart`:

- L334 retry-limit → `markNeedsReview`
- L341–L347 stale site cache → `markNeedsReview`
- L352–L363 site missing/inactive/mismatch → `markNeedsReview`
- L458, L484, L492 further review paths (identity/session/window)

None of these conditions includes "the fix was mocked", "the fix was implausibly accurate", "the device time jumped", or "the site snapshot was tampered". A spoofed offline event with an in-range coordinate and a fresh site cache synchronizes as a normal accepted attendance.

### 11.4 Review submission

`lib/features/attendance/offline/attendance_review_service.dart`:

- L101 `syncFor` pushes `needs_review` rows and pulls decisions.
- Photo is optional evidence.
- No mock/integrity field is submitted.

---

## 12. Firestore Security Rules — Server-Side Validation

### 12.1 Attendance create

`firestore.rules:265–277` `attendanceCreateOk()`:

- `userId` string
- `date` timestamp
- `createdAt == request.time`
- `checkOutTime == null`
- `status in ['present','late']`
- `checkInVerified is bool`
- `withinServerSkew(checkInTime)`
- `attendanceDayOk()`

**No reference to `checkInLocation`, `latitude`, `longitude`, `distanceFromOffice`, `checkInSiteId`, or any geofence.** A create with `checkInLocation` omitted entirely still passes, provided the remaining fields are valid. (The client model tolerates a missing location on read: `attendance_record.dart` maps `checkInLocation` without a hard requirement, consistent with the rules.)

### 12.2 Attendance update (check-out)

`firestore.rules:283–296` `attendanceUpdateOk()`:

- `changed.hasOnly([...checkOutTime, checkOutLocation, checkOutPhotoUrl, checkOutSiteId, checkOutSiteName, checkOutVerified])`
- check-out time server-skew and monotonicity checks.

This protects the *history* of the document (check-in fields are frozen). It does **not** validate that `checkOutLocation` is inside a site.

### 12.3 Offline branches

`firestore.rules:351–402`:

- Validate offline origin marker, event id, 7-day window, day bucket, and document-id pattern `uid_[0-9]+`.
- No coordinate predicate.

### 12.4 Review requests

`firestore.rules:739–791` `reviewCreateOk()`:

- L768–L771 accept any `latitude` in `[-90,90]` and `longitude` in `[-180,180]`.
- L739–L745 `reviewCreateKeys()` **does not include `accuracy`**.
- No check that the point is near the claimed site.

### 12.5 Admin approval

`firestore.rules:854–873` `reviewApprovedAttendanceBindOk()`:

- Binds the decision to the daily attendance document, event id, owner, day, event time, and decision timestamp.
- No proximity or evidence validation. An admin approval is an authorization event, not a location proof.

### 12.6 Consequence

A modified client, a script using the Firebase SDK with the employee's credentials, or a spoofing app can write `checkInLocation` = the site's own coordinates directly. The rules will accept it.

---

## 13. Device Binding and Session Trust

`lib/features/auth/service/device_identity.dart`:

- L59 Android: `AndroidDeviceInfo.id` (`Settings.Secure.ANDROID_ID`).
- L60 iOS: `IosDeviceInfo.identifierForVendor`.
- L53–L55 Web: a generated installation id in origin storage, described in-code as **NOT a hardware identifier**.

`resolveBinding` (L22–L29) is a pure equality decision. `binding_invalidation_watcher.dart` documents that a tampered client could ignore server-side revocation.

`attendance_service.dart:284–299` `ensureSessionStillBound()`:

- Re-reads the profile and compares `boundDeviceId`.
- **Fails OPEN** when identity/profile is unreadable (L279–L283 comment, implementation continues).

Binding prevents casual account sharing between two honest devices. It does **not** prove that the bound device is uncompromised, and it does not bind the location fix to the device.

---

## 14. App Attestation (App Check / Play Integrity / DeviceCheck)

`lib/main.dart:43–54`:

```dart
try {
  await FirebaseAppCheck.instance.activate(
    androidProvider: kReleaseMode ? AndroidProvider.playIntegrity : AndroidProvider.debug,
    appleProvider: kReleaseMode ? AppleProvider.deviceCheck : AppleProvider.debug,
  );
} catch (e) {
  print("App Check activation failed (non-fatal): $e");
}
```

Observed facts:

- Activation is wrapped in `try/catch` and is explicitly non-fatal.
- The in-code comment (L40–L42) states enforcement is OFF in the Firebase Console and that "every request works regardless".
- No repository evidence of enforcement enablement, token replay protection, or backend verification.
- Attestation is **not** consulted anywhere in the attendance decision.

### What attestation can and cannot do

| Can | Cannot |
|---|---|
| Show the request came from a genuine, unmodified app binary on a Play-Integrity/DeviceCheck-attested device | Prove the GPS fix is physically real |
| Raise the cost of a fully modified client | Stop a system-level mock provider on an otherwise genuine device |
| Detect some emulators and rooted environments (verdict-dependent) | Detect a spoofed coordinate injected before the app reads it |
| Provide a server-verifiable signal if enforced | Protect the PWA, which has no equivalent |

App Check is a prerequisite for a trustworthy client, **not** a substitute for a server-side geofence. The incident device was running a genuine app; attestation would likely have passed.

---

## 15. Clock and Replay Integrity

### 15.1 Clock

`attendance_service.dart:245–256` `ensureClockSane()`:

- Probes NTP; on probe failure (`catch` at L249–252) it **returns and continues** (fails OPEN).
- Rejects offsets > 10 minutes only when the probe succeeds.

Backstop: `firestore.rules:247–250` `withinServerSkew(t)` allows `request.time - t < 5m` and `t - request.time < 2m`. Because `checkInTime`/`createdAt` are server-stamped, the day bucket cannot be forged beyond that window. This is a genuine, working control and should not be weakened.

### 15.2 Replay / offline

- Offline events are accepted up to 7 days old (`withinOfflineWindow`, rules L321–325).
- Document id must match `uid_[0-9]+` (rules L341–343), and create-only transitions prevent rewriting a day.
- Retries converge via read-first/read-back.

Residual risk: a 7-day replay window means a spoofed offline event can be queued and submitted later, and will pass all current review gates if its coordinates are in range and the site cache was fresh.

---

## 16. Fraud Detection and Observable Evidence

`lib/features/attendance/reports/model/report_builder.dart`:

- L24 `maxPlausibleSpeedKmh = 300.0`
- L30–L37 `isImpossibleSpeed`
- L176–L183 `_flagImpossibleTravel`
- L252 "Impossible travel" detail
- Duplicate-day detection is also present.

Characteristics:

- **Client-side**, computed in memory, never written (`report_builder.dart:6–10`).
- **Admin-triggered**, not write-time.
- Detects only duplicates and physically impossible travel.
- Produces no immutable audit record.

What a spoofed Blue Map check-in looks like to this detector: normal coordinates, normal speed, no duplicate, no anomaly. It is invisible.

Additional observability gaps:

- No server-side log of rejected/accepted location decisions.
- No record of the mock flag even when it was available.
- No device-integrity verdict stored with the attendance row.
- No signal for "accuracy suspiciously perfect" or "coordinates identical to site center across many employees".

---

## 17. Threat Matrix

| # | Threat | Preconditions | Current control | Result | Residual risk |
|---|---|---|---|---|---|
| T-01 | Mock-location app selected in Developer Options (Blue Map) | Android Developer Options | None (`isMocked` ignored) | **Succeeds** | **Critical** |
| T-02 | Modified client / patched APK writes in-range coords | Employee credentials | Firestore rules shape-only | **Succeeds** | **Critical** |
| T-03 | Direct Firestore SDK write with employee token | Credentials | Rules do not check coordinates | **Succeeds** | **Critical** |
| T-04 | Offline event queued with in-range spoofed coords | App usable | `needsReview` ignores provenance | **Succeeds** | High |
| T-05 | PWA geolocation override / DevTools sensor | Browser access | `isMocked` hardcoded false | **Succeeds** | High |
| T-06 | Clock manipulation to forge a day | Device settings | NTP guard (fails open) + server skew | **Blocked** in normal case | Low |
| T-07 | Replay an old offline event | Local DB access | 7-day window + id pattern | Partially blocked | Medium |
| T-08 | Account sharing across devices | Two devices | `boundDeviceId` binding | Blocked for honest devices | Medium |
| T-09 | Emulator / rooted device | Technical skill | None | **Undetected** | Medium |
| T-10 | Admin approves a fabricated review request | Admin account | Bind-to-document only | **Succeeds** | Medium |
| T-11 | GPS jamming / relay (real RF attack) | Hardware | None | **Undetected** | Low–Medium |
| T-12 | VPN use while on-site | VPN app | None | **No effect** — must not be treated as fraud | None (correctly) |

**Explicit non-finding:** VPN usage is not evidence of spoofing. IP geolocation is coarse, frequently wrong for mobile carriers, and must never be used to reject an employee. Any future control that treats VPN use as a rejection signal is out of policy and is not recommended here.

---

## 18. Independent Presence Verification (QR / BLE / NFC)

None of these exist in the codebase. They are assessed only as options.

| Mechanism | Strength | Weakness | Fit |
|---|---|---|---|
| Rotating on-site QR (server-signed, short TTL) | Cheap, no new hardware, works on all platforms, strong against remote spoofing | Requires a display/tablet at the site; a photo of the QR can be shared unless TTL is very short and bound to the check-in nonce | **Best Phase-3 starting point** |
| BLE beacon | Proximity-ish, works indoors, no user action | Beacons can be relayed; needs hardware and battery/permission work; iOS background BLE constraints | Good later phase |
| NFC tag | Very hard to spoof remotely; tap is explicit | Needs physical tag per site; Android-only reliable; iOS NFC constraints | Strong for fixed sites |
| On-site Wi-Fi/BSSID | Free, hard to fake remotely | BSSID spoofing, NAT, corporate Wi-Fi sprawl; privacy concerns | Weak alone; useful as one signal |
| Supervisor confirmation | Human judgment | Collusion, delay, no evidence trail | Escalation only, never sole proof |

**Design rule:** an independent factor should *raise assurance*, not silently replace GPS. It should also never be the only thing standing between an employee and their pay without an appeal path.

---

## 19. Privacy, Operational, and Legal Risks

### 19.1 Privacy

- Location is personal data. Continuous or background collection is disproportionate for attendance and increases legal exposure.
- The current design is on-demand only (`tracking_service.dart` writes one live `location_requests/{userId}` document, overwritten, no history). This is a **good** privacy property and should be preserved.
- Any new anti-spoofing telemetry (mock flag, integrity verdict, BSSID) must be documented, minimized, and retained only as long as needed for payroll dispute resolution.
- Egypt: Law No. 151 of 2020 on Personal Data Protection applies. Lawful basis, notice, purpose limitation, and data-subject rights must be documented before expanding collection.

### 19.2 Operational

- False positives will happen: genuine GPS drift, indoor fixes, dual-SIM travel, phone repairs, OS updates.
- A blocked check-in must always offer a clear reason and a human appeal route; otherwise staff will find workarounds (shared devices, borrowed phones), which is worse than the original risk.
- Review queues must be staffed. A `needs_review` state with no reviewer becomes a silent payroll failure.

### 19.3 Disciplinary / legal

- Never terminate or dock pay solely on a mock-location flag. The flag is a technical signal with known false positives and is spoofable in both directions.
- Preserve evidence (server timestamp, raw coordinates, accuracy, mock flag, app version, attestation verdict) before drawing conclusions.
- Treat the Blue Map incident as a policy violation to be handled through HR with evidence, not as proof that the individual "hacked" anything.

### 19.4 Anti-patterns explicitly rejected

| Anti-pattern | Why rejected |
|---|---|
| Rejecting employees because they use a VPN | VPN is not location spoofing; mobile carriers and corporate networks routinely route traffic |
| Trusting IP geolocation as proof | City-level at best; wrong for CGNAT, roaming, and VPN |
| Treating Play Integrity / DeviceCheck as GPS proof | They attest app/environment, not physical position |
| Silent blocking with no reason | Destroys trust, drives workarounds, creates payroll disputes |
| Background continuous tracking "to be safe" | Disproportionate, privacy-invasive, legally risky |

---

## 20. Phased Remediation Plan

> All phases are proposals. Nothing below has been implemented. Each item names the exact control, the failure mode it closes, and its known limitation.

### Phase 1 — Immediate containment (0–7 days)

| # | Action | Closes | Limitation |
|---|---|---|---|
| P1-1 | Read `Position.isMocked` in the position pipeline and reject the punch with an explicit user message; record the flag on the attempt | F-01, T-01 | Bypassed by a modified client or a system-level hook |
| P1-2 | Stop writing `checkInVerified: true` unless a verification actually ran; set it from the real verification outcome (currently `false` in GPS-only mode) | F-02 | Does not itself block spoofing |
| P1-3 | Require `checkInLocation` / `checkOutLocation` and `checkInSiteId` in the attendance rules; reject documents that omit them | F-04 | A spoofed client can still send in-range values |
| P1-4 | Enable App Check enforcement in monitor mode, register the debug token, and alert on failures | F-05, F-19 | Does not prove location |
| P1-5 | Investigate the confirmed incident: preserve the attendance document, device model, app version, and timestamps | Incident | Evidence may already be incomplete |

### Phase 2 — Server-side geofence (1–4 weeks)

| # | Action | Closes | Limitation |
|---|---|---|---|
| P2-1 | Add a Firestore-rules haversine predicate using `math.*` that recomputes distance from the submitted point to the referenced site and rejects points outside `radiusMeters + accuracy` | F-03, F-06, T-02, T-03 | Rules are expression-limited; keep the predicate small and test it. A modified client still controls `accuracy` |
| P2-2 | Validate `distanceFromOffice` server-side or stop trusting/storing the client value | F-17 | None significant |
| P2-3 | Add offline provenance: persist `isMocked`, `accuracy`, and a device-integrity verdict in the local event; submit them; add `needsReview` triggers for mock suspicion and implausible accuracy | F-07, T-04 | Client-supplied provenance is still spoofable |
| P2-4 | Tighten review-request rules: include `accuracy`, require a finite range, and check proximity to the claimed site | F-14 | Admin still needs judgment |
| P2-5 | Add an immutable server-side audit trail for location decisions (Cloud Function or a write-only collection) with tamper-evident timestamps | F-12, F-15 | Operational cost; retention policy required |

### Phase 3 — Independent presence and continuous assurance (1–3 months)

| # | Action | Closes | Limitation |
|---|---|---|---|
| P3-1 | Deploy rotating, server-signed on-site QR codes with a short TTL bound to the check-in nonce | F-18, T-01/T-02/T-04 | Needs a display per site; QR photo-sharing must be mitigated by TTL |
| P3-2 | Evaluate NFC tags for fixed sites and BLE beacons for large campuses | F-18 | Hardware cost; platform constraints |
| P3-3 | Move primary validation into Cloud Functions (callable or Firestore trigger) that recomputes the geofence and writes the verdict server-side | F-03, F-06 | Introduces backend to operate and monitor |
| P3-4 | Add write-time anomaly detection (impossible travel, site-center clustering, repeated identical coordinates) and route to review automatically | F-15 | Tuning cost; false positives |

### Phase 4 — Hardening and governance (3–6 months)

| # | Action | Closes | Limitation |
|---|---|---|---|
| P4-1 | Add root/jailbreak/emulator/tamper signals and store the verdict (not as a sole rejection reason) | F-16, T-09 | Detectable and bypassable; keep as one input |
| P4-2 | Adopt a documented escalation policy: flag → human review → evidence → decision → appeal | Operational risk | Requires HR involvement |
| P4-3 | Publish a privacy notice covering location, integrity signals, retention, and employee rights | Privacy risk | Legal review required |
| P4-4 | Red-team the final design, including a modified client and a PWA geolocation override | All | Must be repeated after major changes |

### Sequencing rationale

- Reading `isMocked` is hours of work and closes the exact incident class, so it goes first.
- A rules-based geofence is the only control that survives a modified client, so it must not wait for the backend.
- Independent presence is the only control that survives a compromised *device*, so it is the long-term answer.
- Attestation alone closes nothing and is deliberately not prioritized as a location control.

---

## 21. Regression Test Matrix

> These are the tests that should exist **after** remediation. They do not exist today.

| # | Test | Platform | Input | Expected |
|---|---|---|---|---|
| RT-01 | Mock fix rejected online | Android | `Position(isMocked: true)`, in-range coords | Check-in blocked, reason shown, attempt logged |
| RT-02 | Mock fix rejected on check-out | Android | `isMocked: true` on check-out | Check-out blocked |
| RT-03 | Real fix accepted | Android | `isMocked: false`, in-range | Check-in succeeds |
| RT-04 | Simulated location rejected | iOS | `isSimulatedBySoftware: true` | Check-in blocked |
| RT-05 | Web path has no mock signal | Web | Any fix | Documented behavior; not silently "verified" |
| RT-06 | Rules reject out-of-range point | Rules unit test | 1 km outside radius | `PERMISSION_DENIED` |
| RT-07 | Rules reject missing location | Rules unit test | No `checkInLocation` | `PERMISSION_DENIED` |
| RT-08 | Rules accept in-range point | Rules unit test | Inside radius + accuracy | Allowed |
| RT-09 | Rules reject oversized accuracy | Rules unit test | `accuracy` absurdly large | `PERMISSION_DENIED` |
| RT-10 | Offline mock event → needs review | Android | Mock flag in local event | `needsReview`, not auto-accepted |
| RT-11 | Offline real event → accepted | Android | Clean event | Syncs normally |
| RT-12 | Review request without accuracy rejected | Rules unit test | Missing/NaN accuracy | Denied |
| RT-13 | Clock skew still blocked | Android | Offset > 10 min | `clockMismatchMessage` |
| RT-14 | NTP unreachable still server-guarded | Integration | Probe failure | Server rules enforce |
| RT-15 | Device rebind invalidates session | Android/iOS | `boundDeviceId` changed | Session invalidated |
| RT-16 | Replay window enforced | Rules unit test | Event 8 days old | Denied |
| RT-17 | App Check failure observable | Integration | Missing token | Monitored, not silent |
| RT-18 | Admin approval still binds to document | Rules unit test | Mismatched event id | Denied |
| RT-19 | VPN does not block a legitimate punch | End-to-end | VPN on, in-range | Allowed |
| RT-20 | Regression: honest GPS drift at boundary | Android/iOS | Accuracy straddles radius | `SiteBoundaryException`, clear message |

---

## 22. Confirmed Blue Map Incident — Root Cause Analysis

### 22.1 Incident record

| Field | Value |
|---|---|
| Device | Android 12 (API 31) |
| ROM | MIUI Global 13.0.4 |
| Method | Developer Options → *Select mock location app* → **Blue Map** |
| Injected coordinate | `30.0507, 31.2489` (outside the premises) |
| Observed result | The app **accepted** the check-in |
| Classification | Confirmed security incident, successful spoof |

### 22.2 What the OS did

On Android 12 / API 31, a fix produced by the selected mock app is delivered to consumers with `Location.isMock()` returning `true`. `geolocator_android` reads exactly that flag at `LocationMapper.java:20,62–67` and puts it into the `is_mocked` field of the platform position. The operating system correctly labelled the fix as fake.

### 22.3 What the app did with it

Nothing.

1. `attendance_cubit.dart:474–476` obtains `Position` objects.
2. L482 stores whole `Position` objects, which still contain `isMocked`.
3. L507–511 selects the "best" fix by `accuracy` only.
4. The returned `Position` goes to `AttendanceService.checkIn`, which passes only `location` (lat/lng as `GeoPoint`) and `accuracy` to `resolveNearestSite` (`attendance_service.dart:325`).
5. `resolveNearestSite` (`L116–L133`) has no mock parameter.
6. `checkIn` stamps `checkInVerified: true` (L377).
7. `checkInWriteMap` (L187–L191) sends the document to Firestore.
8. `firestore.rules:265–277` validates shape and clock, not coordinates.

At no point did any layer ask "was this fix mocked?" or "is this point actually inside the site, according to a trusted party?"

### 22.4 Root cause — primary

**RC-1 — The app discards the mock-location signal that the platform provides.**
`Position.isMocked` is declared (`geolocator_platform_interface-4.2.6/.../position.dart:21,91,167`), populated on Android (`LocationMapper.java:20,62–67`) and iOS (`LocationMapper.m:68`), and never read in `lib/`. This is a single-point omission, and it is sufficient to explain the incident on its own.

### 22.5 Root cause — contributing

**RC-2 — There is no server-side geofence.** Firestore rules accept any coordinate (and even no coordinate). Even a client that ignored the mock flag would be stopped if the server recomputed the distance. It does not.

**RC-3 — The integrity flag is fabricated upstream.** `checkInVerified: true` is hardcoded on a path where no verification ran (`_requirePhoto = false`, `attendance_service.dart:43,377`). This both masks the gap and corrupts audit evidence.

**RC-4 — No independent presence factor.** Nothing outside the device corroborates the employee's physical presence (no QR, NFC, BLE, or on-site network).

**RC-5 — Detection runs too late and too narrowly.** The only anomaly logic is admin-triggered, in-memory, and limited to duplicates and >300 km/h (`report_builder.dart:24,176–183`). A normal-looking spoofed point is invisible.

### 22.6 Attack chain (as executed)

```
1. Enable Developer Options
2. Select mock location app = Blue Map
3. Set coordinate 30.0507, 31.2489 (outside premises)
4. Open Attendance, tap Check In
5. OS returns Position{lat:30.0507, lng:31.2489, accuracy: small, isMocked: true}
6. App drops isMocked, resolves nearest site from the fake point
   → if the fake point is inside the radius, verdict = inside
7. App writes attendance with checkInLocation = fake point,
   checkInVerified = true
8. Rules accept (shape + clock only)
9. Result: employee is marked present while physically elsewhere
```

### 22.7 Why existing controls did not stop it

| Control | Why it failed here |
|---|---|
| GPS geofence | Computed from the spoofed point, so it agreed with the attacker |
| Accuracy-aware verdict | The spoof reported a normal accuracy; the verdict was honestly applied to a dishonest input |
| Device binding | The genuine bound device was used; nothing was shared |
| App Check / Play Integrity | The app was genuine; attestation would pass |
| Clock guard | Time was correct; irrelevant |
| Firestore rules | Only shape/ownership/clock; no coordinates |
| Fraud report | No duplicate, no impossible travel; nothing to flag |
| Review queue | Not triggered; event looked normal |

### 22.8 Corrective sequence for this incident class

1. **Contain:** read `isMocked` and reject; record the attempt.
2. **Enforce:** add the rules-side geofence so a patched client cannot bypass step 1.
3. **Correct evidence:** stop writing `checkInVerified: true` without verification.
4. **Detect:** store provenance (mock flag, accuracy, integrity verdict) and alert on it.
5. **Corroborate:** add a rotating QR / NFC factor for high-assurance sites.
6. **Govern:** document review and appeal; do not punish on a single flag.

### 22.9 What would have prevented it (minimum set)

- Reading `isMocked` and rejecting → would have stopped this exact attack.
- A rules-side distance check → would have stopped it even with the mock check missing, **provided the injected point was outside the radius**.
- Note: if the attacker injects the site's own coordinates, only an independent presence factor or a compromised-device signal helps. This is why Phase 3 exists.

---

## 23. Findings Register (Detailed)

### F-01 — Mock-location flag never read

| Field | Value |
|---|---|
| Severity | **CRITICAL** |
| Platform | Android, iOS |
| Component | Location pipeline / attendance validation |
| Evidence | `geolocator_platform_interface-4.2.6/lib/src/models/position.dart:21,91,167`; `geolocator_android-4.6.2/.../LocationMapper.java:20,62–67`; `geolocator_apple-2.3.13/.../Utils/LocationMapper.m:68`; `attendance_cubit.dart:457–512`; `attendance_service.dart:116–133,325`; zero `isMocked` reads in `lib/` |
| Attack scenario | Select Blue Map as mock app, inject any coordinate, check in |
| Impact | Attendance fraud; payroll and compliance records falsified |
| Exploitability | Trivial — documented Android feature, no root required |
| Mitigation | Reject when `isMocked == true`; log the attempt; surface a clear reason |
| Limitations | Bypassed by patched clients / system hooks; not available on Web |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** |

### F-02 — Hardcoded `checkInVerified: true`

| Field | Value |
|---|---|
| Severity | **CRITICAL** |
| Platform | All native |
| Component | `AttendanceService` |
| Evidence | `attendance_service.dart:43` (`_requirePhoto = false`), `:377` (`checkInVerified: true`), `:209` and `:472` (`checkOutVerified: true`); field semantics at `attendance_record.dart:25–26`; offline honesty at `attendance_tx_store.dart:102–103` |
| Attack scenario | Any accepted GPS-only punch is stored as "verified" although no verification occurred |
| Impact | False audit evidence; admins cannot distinguish verified from unverified punches; incident triage is misled |
| Exploitability | Not an attack vector by itself; it is an integrity defect that amplifies every other one |
| Mitigation | Derive the flag from the actual verification outcome; use a separate `verificationMethod` field (`gps`, `gps+mock-check`, `qr`, `face`) |
| Limitations | Requires a schema/consumer review; do not silently flip existing historical rows |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** |

### F-03 — No server-side geofence

| Field | Value |
|---|---|
| Severity | **CRITICAL** |
| Platform | Backend (Firestore rules) |
| Component | `firestore.rules` attendance block |
| Evidence | `firestore.rules:265–277`, `283–296`, `351–402`; no `functions/`, `cloudfunctions/`, `server/`, or `backend/` directory exists |
| Attack scenario | Write via Firebase SDK with employee credentials, or patch the client, sending in-range coordinates |
| Impact | Complete bypass of the geofence; any employee with modest technical skill can mark presence remotely |
| Exploitability | Low-to-moderate skill; no server component to defeat |
| Mitigation | Rules-side haversine using `math.*`, or a Cloud Function that recomputes distance and writes the verdict |
| Limitations | Rules cannot verify the *source* of coordinates; combine with provenance and independent factors |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** |

### F-04 — `checkInLocation` not required by rules

| Field | Value |
|---|---|
| Severity | **HIGH** |
| Platform | Backend |
| Component | `attendanceCreateOk` |
| Evidence | `firestore.rules:265–277` lists no location field; `AttendanceRecord.fromFirestore` tolerates absence |
| Attack scenario | Submit an attendance document with no location at all |
| Impact | Records with no location evidence still count as present |
| Exploitability | Trivial |
| Mitigation | Require `checkInLocation is latlng`, `checkInSiteId` non-empty, `accuracy` numeric and bounded |
| Limitations | Presence of a field does not make its value honest |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** |

### F-05 — App Check enforcement off

| Field | Value |
|---|---|
| Severity | **HIGH** |
| Platform | All |
| Component | Firebase App Check |
| Evidence | `main.dart:43–54`; in-code comment L40–L42 states enforcement is OFF and requests work regardless |
| Attack scenario | Call Firebase APIs from a non-genuine client or script |
| Impact | Attestation provides no protection today |
| Exploitability | Depends on credential theft or a modified client |
| Mitigation | Enable enforcement in monitor mode first, then enforce; register debug tokens; alert on failures |
| Limitations | Does not prove physical location; PWA has no equivalent |
| Status | **PARTIALLY VERIFIED** (console state not inspectable from the repo) |
| Implementation | **NOT IMPLEMENTED** (enforcement) / **PARTIALLY IMPLEMENTED** (activation) |

### F-06 — Client-side-only geofence decision

| Field | Value |
|---|---|
| Severity | **HIGH** |
| Platform | All |
| Component | `resolveNearestSite` / `SiteMatch.rangeVerdict` |
| Evidence | `attendance_service.dart:116–133`; `site_match.dart:26–91` |
| Attack scenario | Patch or reimplement the client; skip the verdict |
| Impact | Geofence is advisory, not enforcing |
| Exploitability | Moderate (requires app modification) |
| Mitigation | Server-side recomputation (F-03) |
| Limitations | Even server-side, the client supplies the input coordinate |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** |

### F-07 — Offline path carries no mock/integrity evidence

| Field | Value |
|---|---|
| Severity | **HIGH** |
| Platform | Android/iOS/Web offline |
| Component | Offline event, queue, sync |
| Evidence | `offline_event.dart:139–143,421–426,493–502` (lat/lng/accuracy only); `offline_sync.dart:334,341–347,352–363,458,484,492`; `offline_capture.dart` verdict logic; `attendance_review_service.dart:101` |
| Attack scenario | Queue a spoofed in-range event while offline, sync later |
| Impact | Spoofed punches bypass even the client-side gate at sync time |
| Exploitability | Trivial on a mock-enabled device |
| Mitigation | Persist and submit mock/integrity provenance; add review triggers; apply the server geofence to offline creates too |
| Limitations | Offline data is client-authored and therefore not trustworthy by construction |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** |

### F-08 — No attestation-to-location binding

| Field | Value |
|---|---|
| Severity | **HIGH** |
| Platform | Android/iOS |
| Component | Attendance write |
| Evidence | `main.dart:43–54` (activation only); no attestation token or verdict in `checkInWriteMap` (`attendance_service.dart:187–191`) or in offline fields |
| Attack scenario | Genuine app on a genuine device, spoofed location — attestation passes and says nothing about the fix |
| Impact | Creates a false sense of assurance; the incident device would have been attested |
| Exploitability | N/A (design gap) |
| Mitigation | Do not treat attestation as location proof; store the verdict as one signal among several |
| Limitations | Fundamental — no attestation API proves physical position |
| Status | **NOT IMPLEMENTED** (binding) |
| Implementation | **NOT IMPLEMENTED** |

### F-09 — Clock guard fails open

| Field | Value |
|---|---|
| Severity | **MEDIUM** |
| Platform | All |
| Component | `ensureClockSane` |
| Evidence | `attendance_service.dart:245–256`, catch at L249–252 |
| Attack scenario | Block NTP (UDP 123) and set a fake device clock |
| Impact | Local guard skipped; only the server skew window remains |
| Exploitability | Low impact because server stamps are authoritative |
| Mitigation | Keep the server backstop; surface a warning when the probe fails; do not remove the current control |
| Limitations | Failing closed would break offline/captive-portal users |
| Status | **VERIFIED** |
| Implementation | **PARTIALLY IMPLEMENTED** (server backstop works) |

### F-10 — Device-binding guard fails open

| Field | Value |
|---|---|
| Severity | **MEDIUM** |
| Platform | All |
| Component | `ensureSessionStillBound` |
| Evidence | `attendance_service.dart:279–299`, fail-open comment L279–L283 |
| Attack scenario | Make the profile read or identity read fail, then use a stale session |
| Impact | A rebound device can still punch until the watcher/sync gate notices |
| Exploitability | Moderate; requires control of the client or network |
| Mitigation | Keep the watcher and sync gate; consider a server-side binding check |
| Limitations | Failing closed on transient network errors harms legitimate users |
| Status | **VERIFIED** |
| Implementation | **PARTIALLY IMPLEMENTED** |

### F-11 — Device identity is not hardware attestation

| Field | Value |
|---|---|
| Severity | **MEDIUM** |
| Platform | All |
| Component | `DeviceIdentityProvider` |
| Evidence | `device_identity.dart:53–60` (web install id is explicitly not hardware; Android `ANDROID_ID`; iOS `identifierForVendor`); `resolveBinding` L22–L29 |
| Attack scenario | Spoof `ANDROID_ID` on a rooted device, or copy the browser install id |
| Impact | Binding can be defeated; account sharing may go undetected |
| Exploitability | Moderate (root/jailbreak) |
| Mitigation | Treat binding as anti-casual-sharing, not anti-fraud; add attestation and server checks |
| Limitations | Hardware-backed attestation still does not prove presence |
| Status | **VERIFIED** |
| Implementation | **PARTIALLY IMPLEMENTED** (binding exists, assurance is low) |

### F-12 — No continuous or write-time presence verification

| Field | Value |
|---|---|
| Severity | **MEDIUM** |
| Platform | All |
| Component | Tracking + reports |
| Evidence | `tracking_service.dart:9–14` (on-demand, one live document, no history); `report_builder.dart:6–10` (client-side, in-memory) |
| Attack scenario | Spoof once at check-in, then leave |
| Impact | Presence is a single point-in-time claim, never corroborated |
| Exploitability | Trivial |
| Mitigation | Random re-verification (QR/NFC), write-time anomaly detection, server audit log |
| Limitations | Continuous tracking is disproportionate; prefer challenge-response |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** |

### F-13 — Web has no mock signal

| Field | Value |
|---|---|
| Severity | **MEDIUM** |
| Platform | Web/PWA |
| Component | `geolocator_web` |
| Evidence | `geolocator_web-2.2.1/lib/src/utils.dart:28` (`isMocked: false`); `firebase.json` serves `build/web` |
| Attack scenario | Override `navigator.geolocation` or use DevTools sensors |
| Impact | PWA punches cannot be mock-checked at all |
| Exploitability | Trivial for any user with browser DevTools |
| Mitigation | Treat PWA as lower assurance; require an independent factor for PWA punches; consider disabling PWA punches for high-assurance sites |
| Limitations | No browser-standard signal exists |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** (and not implementable client-side) |

### F-14 — Review-request rules accept any in-range coordinate

| Field | Value |
|---|---|
| Severity | **MEDIUM** |
| Platform | Backend |
| Component | `attendance_review_requests` rules |
| Evidence | `firestore.rules:739–745` (no `accuracy` key), `768–771` (only lat/lng range), `854–873` (bind only, no proximity) |
| Attack scenario | Submit a fabricated review request with any valid coordinate; persuade or trick an admin to approve |
| Impact | Admin approval launders a spoofed punch into accepted attendance |
| Exploitability | Moderate; depends on admin behavior |
| Mitigation | Add `accuracy`, proximity vs. claimed site, and server-side anomaly context to the approval screen |
| Limitations | Admin judgment remains the final gate |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** |

### F-15 — Narrow, late, non-persistent fraud detection

| Field | Value |
|---|---|
| Severity | **MEDIUM** |
| Platform | Admin client |
| Component | `ReportBuilder` |
| Evidence | `report_builder.dart:24` (300 km/h), `:176–183` (`_flagImpossibleTravel`), `:6–10` (in-memory, never written) |
| Attack scenario | Spoof with plausible coordinates and normal timing |
| Impact | No detection; no audit trail |
| Exploitability | Trivial |
| Mitigation | Write-time server detection + immutable audit log + site-center clustering checks |
| Limitations | Tuning and reviewer capacity required |
| Status | **VERIFIED** |
| Implementation | **PARTIALLY IMPLEMENTED** (client-side report only) |

### F-16 — No root/jailbreak/emulator detection

| Field | Value |
|---|---|
| Severity | **LOW** |
| Platform | Android/iOS |
| Component | Native layer |
| Evidence | `MainActivity.kt` is a bare `FlutterActivity`; no integrity library in `pubspec.yaml`; no native checks |
| Attack scenario | Rooted device with a system-level location hook |
| Impact | Mock flags can be hidden; attestation may still pass on some setups |
| Exploitability | Moderate |
| Mitigation | Add integrity signals as one input; never as the sole rejection reason |
| Limitations | Detectable and bypassable; high false-positive/maintenance cost |
| Status | **NOT IMPLEMENTED** |
| Implementation | **NOT IMPLEMENTED** |

### F-17 — Client-computed `distanceFromOffice`

| Field | Value |
|---|---|
| Severity | **LOW** |
| Platform | All |
| Component | Attendance record |
| Evidence | `attendance_service.dart:375` writes `match.distanceMeters`; rules never validate it |
| Attack scenario | Write an arbitrary small distance |
| Impact | Misleading evidence in reports |
| Exploitability | Trivial |
| Mitigation | Recompute server-side or label it as client-reported |
| Limitations | Same root issue as F-03 |
| Status | **VERIFIED** |
| Implementation | **NOT IMPLEMENTED** |

### F-18 — No independent presence factor

| Field | Value |
|---|---|
| Severity | **INFO** |
| Platform | All |
| Component | Product design |
| Evidence | No QR/NFC/BLE/network presence code or dependency in the repo |
| Attack scenario | Inject the site's own coordinates; GPS agrees with the attacker |
| Impact | Even a perfect GPS validation can be satisfied by a spoofed point |
| Exploitability | Trivial once GPS-only trust is the model |
| Mitigation | Add QR/NFC/BLE as a corroborating factor |
| Limitations | Hardware, staffing, and UX cost |
| Status | **NOT IMPLEMENTED** |
| Implementation | **NOT IMPLEMENTED** |

### F-19 — Debug App Check provider / token

| Field | Value |
|---|---|
| Severity | **INFO** |
| Platform | Android/iOS non-release |
| Component | `main.dart` |
| Evidence | `main.dart:45–50` selects `AndroidProvider.debug` / `AppleProvider.debug` outside release; no debug token registered in-repo |
| Attack scenario | None in production release builds; affects test fidelity |
| Impact | Attestation behavior in debug differs from production; tests do not prove enforcement works |
| Exploitability | N/A |
| Mitigation | Register debug tokens; run at least one enforced smoke test in a release build |
| Limitations | Console-side action |
| Status | **PARTIALLY VERIFIED** |
| Implementation | **PARTIALLY IMPLEMENTED** |

---

## 24. What Is Actually Implemented (Protective Inventory)

To avoid overstating the posture, this is the honest list of controls that **do** exist and work:

| Control | Where | What it actually protects |
|---|---|---|
| Server-stamped event times | `attendance_service.dart:187–191`; rules `withinServerSkew` | Prevents forging the day/time of a punch |
| Day-bucket pinning | rules `attendanceDayOk`, `attendanceOfflineDayOk` | Prevents shifting a punch to another day |
| Check-in field freezing | rules `attendanceUpdateOk` `hasOnly([...])` | Prevents rewriting check-in history on check-out |
| Ownership checks | rules `requesterUid()`, doc-id patterns | Prevents writing another user's attendance |
| Offline 7-day window + id pattern | rules `withinOfflineWindow`, `offlineDocIdOk` | Limits replay and cross-user writes |
| Device binding | `device_identity.dart`, `ensureSessionStillBound` | Deters casual account sharing |
| On-demand location only | `tracking_service.dart` | Privacy: no continuous tracking, no history |
| Accuracy-aware geofence | `site_match.dart` | Honest handling of GPS error |
| Impossible-travel report | `report_builder.dart` | Post-hoc detection of extreme anomalies |
| App Check activation | `main.dart` | Groundwork for attestation (not enforced) |

**None of these is a substitute for server-side geofence validation or mock detection.** The two critical gaps are structural, not tuning issues.

---

## 25. Risk Acceptance and Open Questions for the Owner

The following require an owner decision; the audit does not decide them.

1. **Assurance target.** Is a genuine-but-spoofable device acceptable if a rotating QR is required at high-assurance sites, or must every punch require an independent factor?
2. **PWA policy.** Should browser punches remain allowed? They cannot be mock-checked. Options: allow with lower assurance, require an extra factor, or disable for attendance.
3. **`checkInVerified` semantics.** Should it mean "face verified", "location verified", or "any verification"? A new explicit field is recommended rather than redefining it.
4. **Offline policy.** Keep 7-day offline, or reduce it now that spoofed events can be queued?
5. **Retention.** How long should raw coordinates, accuracy, mock flag, and integrity verdicts be retained for dispute resolution?
6. **Disciplinary use.** Which signals may be shown to HR, and which require human confirmation first?
7. **Incident handling.** Is the Blue Map incident being handled as a policy/HR matter with preserved evidence?

---

## 26. Audit Limitations

- No runtime access to Firestore documents, App Check console state, or the incident device.
- Findings are based on the pinned commit plus pre-existing working-tree changes; behavior may differ if those changes are reverted or superseded.
- Plugin internals were read from the installed Pub cache; upgrades may change `isMocked` behavior.
- iOS signals were verified in plugin source but not exercised on a device.
- The Web path cannot be fully assessed for spoofing because the browser exposes no such signal.
- This audit does not test the Firestore rules with the emulator; rule findings are static-analysis conclusions.
- No legal advice is given; privacy findings require counsel review.

---

## 27. Sign-Off Gate

**Phase 0 is complete when the owner accepts this report.**

No remediation was performed. No source, rules, schema, dependency, or git state was modified. The only artifact produced is this document.

**Next action requires explicit owner approval.** Do not begin Phase 1 until the owner confirms:

- the assurance target (Section 25, item 1),
- the PWA policy (item 2),
- the `checkInVerified` semantics decision (item 3).

---

*End of report.*
