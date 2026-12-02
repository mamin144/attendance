# Phase B — location baseline measurement (non-production)

Purpose: replace assumptions about fix quality with measured aggregates, without
touching production.

**Hard rules for every capture session**

- No deploy, no Firebase/Firestore/Rules/Functions/Console change.
- No production employee data: test accounts and test devices only.
- No coordinates in any log, CSV, or report. A sample carries a **signed
  distance to the zone boundary**, never a latitude/longitude.
- Do not change attendance acceptance behaviour while measuring. Phase B only
  observes.
- Do not run the app against production Firebase for measurement. Use a local
  build with no Firestore writes, or a standalone probe that only calls the
  platform location API.

---

## 1. What is measured

Per reading:

| Question | Field |
|---|---|
| How good was the fix? | `accuracy_m` (blank = platform reported nothing) |
| Was it fresh? | `fix_age_s` (fix timestamp → moment of use) |
| How long did it take? | `time_to_fix_s` (request start → first usable fix) |
| Where relative to the zone? | `signed_distance_m` (positive inside, negative outside) |
| Which zone? | `radius_m` (0 for polygon captures) |

Per session: `platform`, `device`, `permission` (precise/approximate),
`environment` (indoors/outdoors/urban/vehicle). Results are reported per cell,
never pooled across platforms.

---

## 2. Capture file schema

UTF-8 CSV. `#` starts a comment line. Header is mandatory. Unknown or
duplicate columns are rejected, so an accidental `latitude` column fails the
import instead of leaking coordinates.

```csv
platform,device,permission,environment,accuracy_m,fix_age_s,time_to_fix_s,signed_distance_m,radius_m,note
android,Mi Note 10 Lite,precise,outdoors,12.4,1.8,3.2,42.0,100,
android,Mi Note 10 Lite,precise,indoors,28.0,2.4,6.1,8.5,100,near window
web,Chrome 156,approximate,indoors,65.0,4.0,2.1,-15.0,100,no GPS
```

`note` is optional and must contain no personal data.

### How to obtain `signed_distance_m` without recording coordinates

At capture time, distance from the tested point to the zone boundary is
computed locally and only that number is written down. For a circle:
`signed = radius − distance_to_centre`. For a polygon later:
`signed = distance_to_nearest_edge`, positive inside. The absolute position
never leaves the device.

If a session cannot compute the distance (no configured test zone), record
`radius_m` and omit the sample — a guess would corrupt the baseline.

---

## 3. Running the report

```bash
dart run tool/location_baseline/bin/baseline_report.dart captures/android.csv
dart run tool/location_baseline/bin/baseline_report.dart captures/web.csv --out reports/web.md
```

Output is aggregate-only: P50/P90/P95 accuracy, P50/P90/P95 time-to-fix,
P90 fix age, stale share, quality classes, verdict distribution, and the share
of readings whose uncertainty region crosses the boundary.

Capture files and generated reports are **not** committed. Keep them in a
local, access-controlled directory (or `%TEMP%` on this machine).

---

## 4. Settings currently encoded

These are Phase B **test settings**, proposed by the owner, not approved
production policy. They live in `stats.dart` and nowhere else.

| Setting | Value | Meaning |
|---|---|---|
| confident accuracy | ≤ 20 m | may be treated as a confident reading |
| marginal band | (20, 35] m | gather more consecutive readings |
| retry / wait | > 35 m or unreported | do not accept on this reading |
| max reading age | 15 s | older readings are not evidence of "present now" |
| boundary tolerance | 0 m | never accept a point outside the zone |
| outside band | 50 m | unchanged shipped value |

The harness refuses a positive tolerance by construction: expanding the fence
is a policy change, not a measurement.

Changing a setting is a one-line edit here and re-running the report; it never
alters the app.

---

## 5. Radius cap: what the project actually contains

There is **no numeric maximum radius** in the codebase. The only bound is
`radiusMeters > 0` in three places:

- `firestore.rules:168` — `d.radiusMeters is number && d.radiusMeters > 0`
- `lib/features/attendance/sites/model/site_model.dart:163` — "Radius must be
  greater than 0"
- `lib/features/attendance/offline/offline_bootstrap.dart:268` — cache
  acceptance

The admin form (`admin_sites_view.dart`) does not cap the value either.

Therefore the current effective value is **unbounded above**, and any cap is a
new decision that requires separate owner approval. This report records the
fact; it does not propose a number.

---

## 6. Status of measurements

No field measurements have been taken yet. The harness and schema exist so
that captured data is classified consistently and cannot drift into invented
statistics. An empty capture renders `_No samples captured yet._` rather than a
plausible-looking table.

Platforms still to capture, and their obstacles:

| Platform | Obstacle |
|---|---|
| Android native | device present (`Mi Note 10 Lite`, Android 12); needs a local, no-Firestore probe build |
| Web / PWA (desktop Chrome/Edge) | host present; desktop positioning is network-based and not representative of a phone |
| iPhone Safari | no iPhone available |

---

## 7. Tests

```bash
flutter test test/location_reliability/baseline_stats_test.dart
```

Covers percentile maths, CSV strictness, the quality/freshness boundaries, and
an equivalence proof between `verdictFor` and the shipped circle rule — plus
the no-expansion property.

The 44 pre-existing `AppLocalizations.of(context)!` widget-test failures are a
known baseline and are not touched here; see
`anti-spoofing-phase-a-baseline-report.md` §3 (G-12).
