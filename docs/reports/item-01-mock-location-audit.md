# بند 1 — تدقيق أمان Mock Location (007 skill)

## الحالة
✅ مكتمل — تقرير: `mock-location-audit.md`

## الفكرة
مراجعة كود كشف/رفض المواقع المحاكاة (mock GPS) للتأكد من إغلاق الثغرات، باستخدام skill `007` (security audit) + multiple agents. لا تغييرات على منطق الحضور/الرفض — تدقيق فقط.

## ما تم تنفيذه
- فحص `LocationTrustEvaluator` (mock signal available / positively mocked / invalid).
- فحص `AttendanceCubit._getCurrentLocation` — centralized trust decision (لا يمكن تجاوزها عبر provider محقون).
- فحص `MockLocationDetectedException` + رسالة generic.
- تقرير `mock-location-audit.md` (في جذر المشروع).

## الاختبارات
- `test/attendance/mock_location_guard_test.dart` — cubit guard (رفض check-in/check-out، لا writes).
- `test/attendance/location_trust_test.dart` (إن وُجد) — trust evaluator.

## ملاحظات
- Device App Check debug token غير مُسجَّل (debug عادي، لا يمنع).
- لم تُنشر أي قواعد (لا Not needed here).

---
**تاريخ:** 2026-11-15  
**الملفات:** `lib/features/attendance/location/location_trust.dart`, `lib/features/attendance/cubit/attendance_cubit.dart`
