# بند 2 — قبول طلبات المزامنة المعلقة (Admin approve pending sync)

## الحالة
✅ مكتمل

## الفكرة
المسؤول (Admin) يراجع طلبات الحضور `needs_review` (التي فشلت المزامنة/التحقق) ويوافق/يرفض. الموظف يرى verdict counts (Sent/Approved/Rejected/Waiting). إضافة "Show on map" للمسؤول لمراجعة الموقع على الخريطة وتحديد داخل/خارج النطاق.

## ما تم تنفيذه
### Admin side
- شاشة `AttendanceReviewView` (موجودة مسبقًا) — قبول/رفض عبر transaction (approval يطبق evidence على السجل oficial، rejection يكتب decision فقط).
- **جديد:** زر "Show on map" في بطاقة المراجعة → `PositionMapView.show(...)`:
  - النطاق (zone) مُعاد بناؤه من **النسخة المُجمّدة** (site name + radius) — لا إعادة قراءة live.
  - `isWithinRadius: null` → الخريطة لا تحكم (القرار للإدارة).
  - يعرض fix + zone + distance/coordinates/time في bottom card.

### Employee side
- `offline_queue_sheet.dart` — verdict counts (Sent/Approved/Rejected/Waiting) موجود مسبقًا.

## الاختبارات
- `test/attendance/reports/*` (N/A — review tests in `test/attendance/`).
- `dart analyze lib/` → 0 errors.

## الملفات
- `lib/features/attendance/review/view/attendance_review_view.dart` (+imports SiteModel, PositionMapView; +map button; +`l` in `_ReviewCard.build`)
- `lib/features/attendance/view/position_map_view.dart` (verdictText/showFixMarker — موجود مسبقًا)

---
**تاريخ:** 2026-11-15
