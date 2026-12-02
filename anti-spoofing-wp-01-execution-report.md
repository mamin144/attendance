# WP-01 Execution Report — Client-Side Mock Location Detection

**Work package:** WP-01 — Immediate Android/iOS Mock Detection
**Source documents:** `anti-spoofing-phase-0-security-audit.md`, `anti-spoofing-phase-1-implementation-plan.md`
**Branch:** `ios-pwa`
**Baseline HEAD:** `59fbea70ff4b1df6d79b895a858265ab4fed5c12`
**Status:** Implementation complete, unit/widget-tested, **not** device-verified, **not** deployed
**Commit / push / deploy:** none (all changes remain uncommitted)

| Label | Meaning in this report |
|---|---|
| **IMPLEMENTED** | Code exists in the working tree and is reachable from the real call paths |
| **TESTED** | Covered by an automated test that was executed and passed in this session |
| **NOT TESTED** | Implemented or claimed by the plan, but **no** execution evidence exists |
| **BLOCKED** | Cannot be completed without a decision or environment not available here |
| **OUT OF SCOPE** | Deliberately excluded from WP-01 by the authorization |

---

## 1. Objective and authorization

Stop coordinates from a **positively reported** Android mock provider or iOS simulated location from producing an attendance record, and give the employee a clear, localized recovery message.

Authorized scope, all delivered:

- Android mock detection via the platform signal already surfaced by `geolocator`
- Flutter `Position.isMocked` consumption
- iOS native simulated-location detection **only where the plugin supplies a reliable positive signal**
- One centralized trust decision
- Hard rejection of positively mocked fixes
- Consistent check-in / check-out handling
- Deterministic multi-reading handling
- Localized (Arabic + English) user message
- Focused tests
- This report

Explicitly **not** touched: Cloud Functions, Firestore Rules, App Check, Play Integrity / App Attest / DeviceCheck, root/Magisk/Zygisk/Xposed/Frida/instrumentation detection, APK tamper protection, QR/NFC/BLE, new presence fields, `checkInVerified`/`checkOutVerified` semantics, historical attendance, schemas/migrations, offline queue architecture/retention, geofence configuration, site coordinates/radius, auth flows, UI redesign, dependency upgrades.

No dependency was added or upgraded. `pubspec.yaml` / `pubspec.lock` changes in the working tree are pre-existing user work, not WP-01.

---

## 2. Files changed

### New files (WP-01 only)

| File | Lines | Purpose |
|---|---|---|
| `lib/features/attendance/location/location_trust.dart` | 171 | Trust statuses, decision, exception, evaluator, batch selection |
| `test/attendance/location_trust_test.dart` | 192 | Evaluator, mixed-reading policy, localization-copy tests |
| `test/attendance/mock_location_guard_test.dart` | 233 | Cubit check-in/check-out guard + localized widget tests |

### Modified files (WP-01 edits only)

> Every modified file below **already contained uncommitted user changes** before WP-01 started. The working-tree diffs are therefore mixed. Line counts in `git diff --stat` are **not** WP-01-only and must not be read as the size of this work package.

| File | WP-01 change |
|---|---|
| `lib/features/attendance/cubit/attendance_cubit.dart` | Import of trust module; `_locationTrust` field; `locationTrust` constructor parameter; `_defaultPositionProvider` returns the batch-selected accepted fix; `refreshLocation()` evaluates trust and catches the mock exception; `_getCurrentLocation({required bool isCheckIn})` evaluates trust and emits the rejection state; `_captureOffline` catches `MockLocationDetectedException` before the generic handler; `_emitMockLocationRejection` |
| `lib/features/attendance/cubit/attendance_state.dart` | `AttendanceStatus.mockLocationRejected` |
| `lib/features/attendance/offline/offline_capture.dart` | Per-reading trust gate inside `_resolveEligibleSite`: rethrow on mocked, discard invalid, never select mocked |
| `lib/features/attendance/view/attendance_tab.dart` | Localized rejection snackbar branch (first, with early return); persistent `_ReadinessBody` notice with retry action |
| `lib/features/attendance/service/mock_geolocator.dart` | Optional `isMocked` parameter on `positionAt(...)` for tests |
| `lib/l10n/app_en.arb`, `lib/l10n/app_ar.arb` | `attendanceMockLocationTitle`, `attendanceMockLocationMessage` |
| `lib/l10n/app_localizations.dart`, `app_localizations_en.dart`, `app_localizations_ar.dart` | Manual additions of the same two keys (no `flutter gen-l10n` run) |
| `test/attendance/fake_attendance_service.dart` | `TestAttendanceCubit` forwards `super.locationTrust` |
| `test/attendance/offline/offline_capture_test.dart` | New `mock location rejection (WP-01)` group |

No file was deleted, reset, stashed, checked out, restored, or reformatted. No pre-existing modification was reverted.

---

## 3. Trust model

One module owns the verdict: `lib/features/attendance/location/location_trust.dart`.

```text
LocationTrustStatus { trusted, mocked, signalUnavailable, invalid }
```

Evaluation order is fixed and platform-independent:

1. `position.isMocked == true` → **mocked** (checked before platform capability, because a positive flag is meaningful even where `false` is not)
2. Non-finite / out-of-range coordinates, or non-finite / negative accuracy → **invalid**
3. Platform does not expose a usable mock signal → **signalUnavailable**
4. Otherwise → **trusted**

`isAccepted` is true for **trusted** and **signalUnavailable** only. `invalid` is discarded. `mocked` is a hard rejection.

`LocationTrustEvaluator({bool? mockSignalAvailable})` is injectable so tests stay deterministic. When the override is null it derives capability from `kIsWeb` and `defaultTargetPlatform` (Android only). It does not parse OS versions and does not use conditional imports.

`MockLocationDetectedException extends AppException` with code `mock-location`. It exists so the cubit and offline capture can distinguish "positively mocked" from "bad reading" and reject without writing anything.

**"Trusted" is a narrow claim.** It means only that the available client mock signal was supported and did not flag the fix. It is **not** proof of physical presence, and it says nothing about rooted devices, runtime hooks, or modified clients.

**IMPLEMENTED / TESTED**

---

## 4. Android detection

**Source of the signal:** `geolocator_android` 4.6.2 maps `Position.isMocked` to `android.location.Location.isMock()` on API 31+ and `isFromMockProvider()` on API 18–30 (`LocationMapper.java:20`). The flag is meaningful for both `true` and `false` on Android.

**Behavior in Attendance:**

- `isMocked == true` → `LocationTrustStatus.mocked` → hard rejection, no attendance write
- `isMocked == false` on Android → `trusted` if the fix is plausible
- This is the API 31 / Android 12 path that the Phase 0 Blue Map incident ran on

**Blue Map detection:** **IMPLEMENTED.** The app now asks the OS for the mock flag, which the Phase 0 audit identified as the missing step.

**Physical Blue Map verification:** **NOT TESTED.** No Android device, no Blue Map / mock-provider app, and no emulator mock-location run was performed in this session. Nothing in this report demonstrates that a real Blue Map fix is rejected on hardware.

---

## 5. iOS native simulated location

**Source of the signal:** `geolocator_apple` 2.3.13 populates `Position.isMocked` only on **iOS 15+**, from `location.sourceInformation.isSimulatedBySoftware` (`Utils/LocationMapper.m`). The project's iOS deployment target is **13.0**, and there is no `ios/Podfile` in the repository.

**Behavior in Attendance:**

- `isMocked == true` → `mocked` → hard rejection (positive signal only)
- `isMocked == false` → **`signalUnavailable`**, never `trusted`, because on iOS 13–14 the plugin cannot distinguish "genuine" from "not reported"
- The evaluator deliberately does **not** parse the runtime OS version and does **not** use conditional imports. This keeps the `false` case honest on every iOS version at the cost of not claiming trust on iOS 15+ either. That is the conservative choice and is documented in the code.

**Capability status:** **IMPLEMENTED (positive signal only) / LIMITED.**

**iOS simulator verification:** **NOT TESTED.** No simulator run, no native mapping test on device.

No iOS capability was invented: `isMocked == false` on iOS is never treated as genuine.

---

## 6. Web / PWA

`geolocator_web` 2.2.1 hardcodes `isMocked: false` in `utils.dart`. That value is not evidence of anything, so it cannot be read as "genuine".

**Behavior in Attendance:**

- Web is classified **`signalUnavailable`** by the default evaluator (`kIsWeb` → no mock signal)
- `signalUnavailable` is accepted, so **existing Web/PWA attendance behavior is preserved** — no new rejection, no regression
- A Web reading is never labelled `trusted`

**PWA limitation (permanent for WP-01):** browser geolocation cannot supply a mock-location signal, so PWA attendance has **no client-side mock rejection** in this work package. PWA hardening is dependent on the later QR/attestation work packages and is **OUT OF SCOPE** here.

**IMPLEMENTED (classification) / TESTED (classification) / OUT OF SCOPE (PWA rejection)**

---

## 7. Mixed-reading policy

`_defaultPositionProvider` can sample up to 5 readings. `selectBestAcceptedFix(readings)` applies one deterministic policy:

1. **Any** positively mocked reading throws `MockLocationDetectedException` for the whole batch. A mocked fix can never win on accuracy, and a single positive flag is never averaged away.
2. Invalid readings are discarded.
3. The most accurate remaining accepted reading (trusted or signal-unavailable) is returned.
4. `null` when every reading is invalid — the caller then fails with the existing "reliable location fix" error, never with a fake success.

The policy is conservative by design: the cost of a false rejection is one retry, the cost of a false acceptance is a fraudulent attendance record.

**IMPLEMENTED / TESTED**

---

## 8. Check-in and check-out

Both paths now share the same gate through `_getCurrentLocation({required bool isCheckIn})`:

- `_getCurrentLocation` reads a fix, evaluates it with the injected `_locationTrust`, and on `isPositivelyMocked` calls `_emitMockLocationRejection(isCheckIn: ...)` and returns `null`
- The existing `null` handling then aborts the operation **before** any service call or queue write
- Check-in passes `isCheckIn: true`; check-out passes `isCheckIn: false`; the rejection state and message are identical
- `refreshLocation()` (the status card) also rejects a mocked fix, so the preview never shows a simulated position as usable

**IMPLEMENTED / TESTED**

---

## 9. Offline capture

`_resolveEligibleSite` in `offline_capture.dart` wraps `readPosition()` in the same trust gate:

- `MockLocationDetectedException` is **rethrown**, not counted as a bad reading — retrying would just sample the simulator again
- Any mocked reading aborts the attempt before a queue row is created
- Invalid readings are still counted/discarded as before
- Cubit `_captureOffline` catches `MockLocationDetectedException` before the generic error branch and emits the rejection state

**No attendance write occurs on rejection**, online or offline.

**Deliberate deviation:** the plan proposed adding `mocked` / `mockedSource` fields to `offline_event.dart` and persisting the evidence. WP-01 authorization excludes new presence fields and offline queue changes. Mocked reads are rejected **before any queue row exists**, so there is nothing to annotate. Evidence persistence is therefore **OUT OF SCOPE per owner authorization** and is recorded in §17.

**IMPLEMENTED / TESTED**

---

## 10. User-facing message

The English exception text is kept in `errorMessage` for logs and tests, but the UI never shows it raw.

| Locale | Title | Message |
|---|---|---|
| English | `Simulated location detected` | `Your device reports a simulated location, so attendance cannot be recorded. Turn off any location simulation app or developer setting, then try again.` |
| Arabic | `الموقع محاكى` | `جهازك بيبلّغ إن الموقع الحالي محاكى (وهمي)، فمش بنسجّل حضور في الحالة دي. اقفل أي تطبيق أو إعداد بيحاكي الموقع، وجرّب تاني.` |

Properties:

- Non-accusatory: describes what the device reports, not what the employee did
- No internal security detail: no mention of providers, packages, plugin internals, or detection logic
- No bypass instructions
- Safe recovery action: turn off simulation, then retry
- Rendered as a localized snackbar (first listener branch, with early `return`) **and** as a persistent readiness notice with the existing `commonRefresh` retry action calling `cubit.refreshLocation()`
- Auto-clears after 8 s; `AttendanceCubit.close()` cancels the timer, so it does not leak
- Uses existing localization and error-display patterns; no new widget system, no UI redesign

**IMPLEMENTED / TESTED**

---

## 11. Automated tests

### Focused run — 48/48 passed

```text
flutter test test/attendance/location_trust_test.dart \
             test/attendance/mock_location_guard_test.dart \
             test/attendance/offline/offline_capture_test.dart
```

### Mandated case coverage

| # | Mandated case | Test(s) | Result |
|---|---|---|---|
| 1 | Mocked fix rejected | `positively mocked fix is always mocked` | **TESTED** |
| 2 | Genuine fix continues | `genuine Android fix is trusted` | **TESTED** |
| 3 | Better-accuracy mock not selected | `a better-accuracy mocked fix is never selected` | **TESTED** |
| 4 | Mixed-reading policy | `any mocked reading rejects the whole batch`, `invalid readings are discarded; best accepted wins` | **TESTED** |
| 5 | Check-in rejected | `check-in rejects a mocked fix and writes nothing` | **TESTED** |
| 6 | Check-out rejected | `check-out rejects a mocked fix and leaves the day unchanged` | **TESTED** |
| 7 | No write after rejection | Same check-in test + offline `rejects a mocked check-in and writes no queue row`, `rejects a mocked check-out without touching the queued day` | **TESTED** |
| 8 | Check-in/check-out consistency | `check-in and check-out reject identically` | **TESTED** |
| 9 | Web unsupported is not proof | `unsupported signal is unavailable, never trusted`, `unsupported-platform readings stay accepted (no signal != proof)` | **TESTED** |
| 10 | Genuine behavior unchanged | `genuine fix is selected unchanged`, `genuine fix still checks in (existing behavior unchanged)` | **TESTED** |
| 11 | Arabic message | `Arabic copy exists and is distinct from English`, `Arabic UI shows the Arabic rejection copy` | **TESTED** |
| 12 | English message | `English copy is clear and non-accusatory`, `English UI shows the localized rejection and retry action` | **TESTED** |

Additional coverage: invalid coordinates, NaN accuracy, all-invalid batch returns null, positive flag on a platform where `false` is meaningless, mocked offline check-out.

All tests are deterministic. They inject `Position` values / `MockGeolocator` and `LocationTrustEvaluator(mockSignalAvailable: ...)`; no real GPS, no device, no network. No existing test was deleted, skipped, or weakened.

### Full attendance suite — 482 passed, 39 failed (all pre-existing)

```text
flutter test test/attendance
→ 00:50 +482 -39: Some tests failed.
```

All 39 failures are confined to three files WP-01 does not touch:

| File | Failures |
|---|---|
| `test/attendance/offline/offline_login_view_test.dart` | 9 |
| `test/attendance/reports/reports_view_test.dart` | 18 |
| `test/attendance/tracking/tracking_view_test.dart` | 12 |

**Cause (confirmed from the run log):** each harness builds a bare `MaterialApp` without `localizationsDelegates`, so `AppLocalizations.of(context)!` is null and throws `Null check operator used on a null value`.

- `lib/features/auth/view/login_view.dart:246`
- `lib/features/attendance/view/attendance_tab.dart:145` (pre-existing line, not a WP-01 edit)
- `lib/features/attendance/reports/view/reports_view.dart:56`
- `_TrackingBody` in `lib/features/attendance/tracking/view/tracking_view.dart:40`

These are **not** claimed as reproduced on a pristine baseline. They are reported as pre-existing failures in untouched files, diagnosed from this run's log. WP-01 introduced no failure in this suite.

---

## 12. Static analysis

```text
flutter analyze <10 WP-01 files>
→ 21 issues, 0 errors, 0 warnings
```

All 21 are **info-level and pre-existing**:

- `avoid_print` in pre-existing `attendance_cubit.dart` and `mock_geolocator.dart` lines
- `non_constant_identifier_names` on the pre-existing `_ActionStack`

No issue originates in `location_trust.dart`, the new tests, or the new l10n keys.

---

## 13. Acceptance criteria mapping

| AC | Criterion | Status | Evidence |
|---|---|---|---|
| AC-01 | Blue Map cannot produce an accepted check-in | **NOT SATISFIED** | Requires the manual WP-08 reproduction and server-log rejection evidence. No device test, no server evidence. |
| AC-02 | Android mock fixes rejected before submission | **PARTIALLY SATISFIED** | Unit/widget rejection **TESTED** (48/48). Manual device verification **NOT TESTED**. |
| AC-03 | iOS native simulated fixes handled per platform signal | **PARTIALLY SATISFIED** | Positive-only handling implemented; `false` never trusted. Simulator/native mapping test **NOT TESTED**. iOS 13–14 support is `signalUnavailable` by platform limitation. |
| AC-11 | Offline events without sufficient evidence stay pending/review | **NOT SATISFIED** | Evidence persistence in the offline queue is **OUT OF SCOPE** for WP-01 by owner authorization. Mocked reads are rejected before a row exists. |

WP-01 was never going to close AC-01 or AC-11 on its own; the plan routes those to WP-08 and WP-03 respectively.

---

## 14. Not tested / limitations / residual risk

**NOT TESTED (no execution evidence):**

- Real Android device with Blue Map or any mock-provider app
- Android emulator extended-controls GPS injection
- iOS simulator simulated location
- iOS physical device
- PWA on a real browser
- Field behavior on low-accuracy or cold-GPS hardware

**Residual risks that remain after WP-01:**

1. **Rooted / hooked devices.** Magisk, Zygisk, Xposed, Frida, or instrumentation can hide or rewrite the mock flag. Out of scope.
2. **Modified clients.** A repackaged APK or a patched JS bundle bypasses this gate entirely. Out of scope (attestation / tamper protection are later WPs).
3. **iOS 13–14.** No mock signal is available. A simulated fix on those versions is accepted as `signalUnavailable` and **cannot be distinguished**.
4. **iOS 15+ `false`.** Deliberately not treated as trusted, because the same value is produced on iOS 13–14. Consequence: iOS never reaches `trusted`, only `signalUnavailable`.
5. **Web/PWA.** No mock detection at all. PWA attendance remains accepted. Dependent on later QR/attestation work.
6. **Client-side only.** This is a deterrence layer, not enforcement. A determined attacker with a modified client is unaffected. Server-side verification is WP-03+ and not started.
7. **False rejections.** A device or OEM that misreports the mock flag will block an honest employee. The message gives a recovery path, but there is no support override in WP-01.
8. **`checkInVerified: true` is still hardcoded online** while `_requirePhoto = false`. That is a pre-existing evidence-integrity defect assigned to WP-02. WP-01 does not change it, and a successful genuine check-in still stamps it.
9. **Batch policy is intentionally blunt.** One positive flag in five readings rejects everything. That is the safe direction but costs a retry.

---

## 15. Git baseline and verification

| Check | Command | Result |
|---|---|---|
| Branch | `git rev-parse --abbrev-ref HEAD` | `ios-pwa` — **unchanged** |
| HEAD | `git rev-parse HEAD` | `59fbea70ff4b1df6d79b895a858265ab4fed5c12` — **unchanged** |
| Whitespace | `git diff --check` | exit `0` (CRLF notices only) |
| Commit / push / deploy | — | **none performed** |
| Firebase Console | — | **not touched** |

**Working-tree scope:** the tree was already dirty at baseline — one staged deletion (`android/.kotlin/sessions/…salive`), staged l10n edits plus ~34 unstaged modifications, and untracked docs/work directories. All of that is preserved byte-for-byte.

**New artefacts attributable to WP-01 only:**

```text
?? lib/features/attendance/location/
?? test/attendance/location_trust_test.dart
?? test/attendance/mock_location_guard_test.dart
?? anti-spoofing-wp-01-execution-report.md   ← this file
```

Everything else in `git status` predates WP-01 or is mixed with pre-existing user edits. Two l10n files show `MM` because they had staged pre-existing changes before WP-01 edited them again.

---

## 16. Deviations from the plan text

| Plan proposal | Delivered | Reason |
|---|---|---|
| `_getCurrentLocation()` returns a `LocationEvidence` object | Returns the accepted fix; trust decided by an injected `LocationTrustEvaluator` at the call sites | Smaller surface, no new model threaded through the cubit, same guarantee. Evidence object becomes relevant only when the offline queue persists it (WP-03). |
| Add `mocked` / `mockedSource` to `offline_event.dart` and persist them | **Not added** | Owner authorization excludes new presence fields and offline queue changes. Mocked reads are rejected before a queue row exists. |
| Filter mocked readings before selection | **Any** mocked reading rejects the whole batch | Stricter and deterministic; removes the "which reading wins" ambiguity and the better-accuracy attack. |
| Trust booleans are self-contained | Four-state model (`trusted` / `mocked` / `signalUnavailable` / `invalid`) | Required to avoid equating "no signal" with "genuine", especially on Web and iOS. |

The first and third are implementation choices within scope. The second is an explicit scope exclusion and the most significant divergence from full WP-01 plan parity.

---

## 17. Out of scope and stop statement

**OUT OF SCOPE — not started, not touched:**

- WP-02 through WP-08
- Cloud Functions, Firestore Rules, App Check
- Play Integrity, App Attest, DeviceCheck
- Root / Magisk / Zygisk / Xposed / Frida / instrumentation detection
- APK tamper protection
- QR / NFC / BLE presence
- New presence fields; `checkInVerified` / `checkOutVerified` semantics
- Historical attendance; schemas and migrations
- Offline queue architecture and retention policy
- Geofence configuration, site coordinates, radius
- Auth flows; UI redesign
- Dependency additions or upgrades

**BLOCKED:** none.

**Final status of WP-01:**

- Android mock detection: **IMPLEMENTED**, unit/widget **TESTED**, physical Blue Map verification **NOT TESTED**
- iOS simulated location: **IMPLEMENTED (positive signal only) / LIMITED**, device **NOT TESTED**
- Web/PWA: **signalUnavailable**, rejection **OUT OF SCOPE**
- Trust model, mixed-reading policy, check-in/check-out, offline pre-write rejection, localization: **IMPLEMENTED / TESTED**
- Acceptance criteria: AC-01 **NOT SATISFIED**, AC-02 **PARTIALLY SATISFIED**, AC-03 **PARTIALLY SATISFIED**, AC-11 **NOT SATISFIED**

**STOP.** WP-01 is closed at this point. No WP-02 or later work has been started, and no commit, push, deploy, or Firebase Console change was made.
