# تقارير البنود (11-Point Improvement Plan)

| بند | الملف | الحالة |
|---|---|---|
| 1 | [item-01-mock-location-audit.md](item-01-mock-location-audit.md) | ✅ |
| 2 | [item-02-admin-approve-pending-sync.md](item-02-admin-approve-pending-sync.md) | ✅ |
| 3 | [item-03-mock-location-silent.md](item-03-mock-location-silent.md) | ✅ |
| 4 | [item-04-gps-accuracy.md](item-04-gps-accuracy.md) | ✅ |
| 5 | [item-05-per-user-site-binding.md](item-05-per-user-site-binding.md) | ✅ |
| 6 | [item-06-polygon-verify-ui.md](item-06-polygon-verify-ui.md) | ✅ |
| 7 | [item-07-lottie-loading.md](item-07-lottie-loading.md) | ✅ |
| 8 | [item-08-simplify-inside-outside.md](item-08-simplify-inside-outside.md) | ✅ |
| 9 | [item-09-profile-drawer.md](item-09-profile-drawer.md) | ✅ |
| 10 | [item-10-team-devices-search.md](item-10-team-devices-search.md) | ✅ |
| 11 | [item-11-reports-per-site.md](item-11-reports-per-site.md) | ✅ |
| 12 | [item-12-security-hardening-4-5-6.md](item-12-security-hardening-4-5-6.md) | ✅ كود + تستات (rules 46/46) / ✅ اتنشر 2026-12-01 |

## APK Release
- `build/app/outputs/flutter-apk/app-release.apk` (70.0 MB)
- مُثبّت على Mi Note 10 Lite (aa997061) — Android 12.

## اختبارات (ملخص)
- `dart analyze lib/` → 0 errors (3 warnings pre-existing).
- 120 tests passed عبر suites المتأثرة.
- Firestore rules: `mockLocationAlerts` مُضافة (deploy pending approval).
