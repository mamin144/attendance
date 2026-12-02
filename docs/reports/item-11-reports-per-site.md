# بند 11 — Reports per-site + Excel export

## الحالة
✅ مكتمل

## الفكرة
تقرير كل موقع لوحده (فلتر) + Excel export للنطاق المُفلتر.

## ما تم تنفيذه
- `ReportsState`: +`siteFilter` (String?, null=all), `availableSites` getter, `filteredReport` getter (details filtered by checkIn/checkOut site name; summary recomputed).
- `ReportsCubit.setSiteFilter(site)`.
- `exportExcel`: uses `state.filteredReport ?? state.report`.
- `canExport`: based on filteredReport.
- View: `_buildSiteFilter` dropdown (DropdownButtonFormField) + empty-state "لا توجد سجلات لهذا الموقع" when filtered empty but report non-empty.
- l10n keys: `reportAllSites`, `reportSiteFilter`, `reportsNoSiteRecords`, `reportsNoSiteRecordsHint` (en+ar).

## الاختبارات
- `reports_cubit_test.dart` — 15/15 green.
- `reports_view_test.dart` — 17/17 green (harness delegates added + assertion fixes).

## الملفات
- `lib/features/attendance/reports/cubit/reports_state.dart`
- `lib/features/attendance/reports/cubit/reports_cubit.dart`
- `lib/features/attendance/reports/view/reports_view.dart`
- `lib/l10n/app_{en,ar}.arb`

---
**تاريخ:** 2026-11-15
