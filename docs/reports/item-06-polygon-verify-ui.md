# بند 6 — Verify polygon + UI polish

## الحالة
✅ مكتمل

## الفكرة
التحقق من أن polygon geofencing يعمل (circle fallback when invalid). تحسين UI: card قابل للضغط، zone line، zone map preview.

## ما تم تنفيذه
- 31/31 geometry tests + 50/50 sites tests (green).
- `_SiteRow` whole-card InkWell → openSiteForm.
- zone-type line (`sitesZoneVertices` / `sitesRadius`).
- map IconButton → `PositionMapView` zone preview (verdictText override, showFixMarker: false).
- `PositionMapData` gained `verdictText` + `showFixMarker`.

## الاختبارات
- `test/attendance/sites/` — 50/50 green.
- geometry tests — 31/31.

## الملفات
- `lib/features/attendance/sites/view/admin_sites_view.dart`
- `lib/features/attendance/view/position_map_view.dart`

---
**تاريخ:** 2026-11-15
- Firestore rules polygon: deployed 2026-11-12 (approved).
