# Polygon Geofencing for Attendance

## Goal
Admins can draw/edit/save an irregular polygon attendance zone (flutter_map, OSM); attendance validates against the polygon online & offline, while circle zones remain fully backward-compatible and no deployment happens (local implementation only).

## Constraints
- No Firebase deploy / no Rules edit / no pubspec dependency added (flutter_map + latlong2 already exist).
- Do NOT weaken: mock-GPS stance, accuracy gates, multi-reading convergence, device binding, review flow, event ids.
- Circle mode is the fallback; polygons are additive.

## Tasks
- [x] 1. Geometry engine `polygon_geometry.dart` + tests (TDD) → Verify: `flutter test test/attendance/sites/polygon_geometry_test.dart`
- [x] 2. `SiteModel`: `zoneType` + optional `polygon` (Firestore round-trip, cached factory, validation, copyWith) → Verify: `dart analyze` + existing sites tests
- [x] 3. `SiteMatch` polygon-aware verdict (inside/boundary/outside, same accuracy gates) → Verify: `flutter test test/attendance/sites/`
- [x] 4. Offline integration: `offline_capture` verdicts/selectors, `site_cache_store`, `offline_bootstrap`, DB v7 migration (sitePolygon/polygon TEXT), `offline_event` + `attendance_review_request` evidence, `offline_sync._siteMatches` → Verify: `flutter test test/attendance/offline/`
- [x] 5. Zone Editor (admin): tap-add vertices, drag, select/delete vertex, undo, clear, area m², numbered markers, semi-transparent fill, save-validate; wire into `admin_sites_view`; l10n (en+ar) → Verify: widget test + `dart analyze`
- [x] 6. Regression: all existing attendance/offline/probe tests stay green; circle behavior byte-identical
- [ ] 7. Security review vs mission §8 checklist; CORRECTION: `validSiteData()` DOES whitelist fields — firestore.rules was extended locally with `zoneType`/`polygon` (NOT deployed; deployment is a required action documented in the report). Note: rules language has no loops, per-vertex validation stays client-side.ange (sites writes already admin-only, fields not whitelisted)
- [x] 8. Central verification: `dart analyze`, all relevant test dirs, `flutter build web --release`
- [ ] 9. Delivery report (A–E) with actual command outputs

## Done When
- Admin can draw, edit, validate, save an irregular polygon zone (editor UI + validation).
- Employees validate attendance against the exact polygon online & offline.
- Circle zones behave exactly as before; no data destroyed; nothing deployed.
