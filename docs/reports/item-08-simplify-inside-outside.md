# بند 8 — تبسيط داخل/خارج النطاق + show zone on map

## الحالة
✅ مكتمل

## الفكرة
الاكتفاء بإخبار الموظف "داخل/خارج" بدون عرض أمتار/مسافة مسموحة. النطاق المسموح يظهر على الخريطة (show on map + zoom + pan).

## ما تم تنفيذه
- بطاقة النتيجة (result card): حذف سطر `attendanceSiteDistance` (meters).
- in-flight location card: verdict only (داخل/حدود/خارج) + accuracy percent.
- **جديد:** IconButton "Show on map" في in-flight card → `PositionMapView.show(...)` zone preview (showFixMarker: false, isWithinRadius: null) — للموظف (role employee) لرؤية النطاق المسموحله.
- `AttemptMapView` (post-check-in) يعرض zone + fix + distance.

## الاختبارات
- `test/attendance/attendance_tab_test.dart` — 9/9 green.

## الملفات
- `lib/features/attendance/view/attendance_tab.dart` (removed distance line + added zone-preview button)
- `lib/features/attendance/view/position_map_view.dart`

---
**تاريخ:** 2026-11-15
