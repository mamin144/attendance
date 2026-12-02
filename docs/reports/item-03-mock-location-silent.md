# بند 1 — كشف Mock Location (صامت) + تنبيه للإدارة

## الحالة
✅ مكتمل — قواعد Firestore معلقة (deploy pending approval)

## السيناريو (حسب توضيحك)
عند اكتشاف mock location:
- **الموظف لا يعرف** (بدون ما knows الuser ان دا حصل) — لا رسالة "تم اكتشافك"، لا error snack.
- التسجيل **لا يُرسل للسيرفر ولا يُسجّل كحضور** (checkIn/checkOut يُلغى).
- في الخلفية يُرسل تنبيه احتيال للإدارة (اسم، متى، موقعه (وهمي)، كل تفاصيله).
- الـ UI يظهر للموظف "داخل النطاق" (باستخدام موقع mock) — لا يكشف الكشف.
- الإدارة تُوبّخ/تحذّر + اتخاذ إجراء (خصم راتب) لاحقًا.

## ما تم تنفيذه
### Cubit (silent)
- `_emitMockLocationRejection` → emit `AttendanceStatus.initial` (لا error، لا snack، لا notice).
- fire-and-forget `_mockAlertService.submit(...)` (unawaited) — best-effort، لا يمنع/يغير state.
- 3 sites (refreshLocation, _getCurrentLocation ×2) — hoisted `fix`/`position` vars.

### Admin screen (read-only)
- `MockAlertsView` (`/mockAlerts`) — قائمة تنبيهات + "Show on map" + immutable hint.
- `MockAlertsCubit` + `MockAlertsState` + `MockAlertModel` + `MockAlertService`.
- Drawer row (admin only, offline hidden).

### UI branches removed
- snack branch + notice branch removed → location card يعرض "داخل النطاق".

### Firestore rules (`mockLocationAlerts`)
- create: self-only + server timestamp; list: admin; get/update/delete: false.

## الاختبارات
- `test/attendance/security/` — 8 tests.
- `test/attendance/mock_location_guard_test.dart` — 5 tests (silent: status==initial + errorMessage null + no writes).

## الملفات
- `lib/features/attendance/security/`
- `lib/features/attendance/cubit/attendance_cubit.dart`
- `lib/core/routes/{route_name,app_router}.dart`
- `lib/features/shell/view/widgets/drawer_widgets.dart`
- `firestore.rules`

---
**ملاحظة:** "الموقع الحقيقي" — OS يُعيد الإحداثيات المُحاكاة عبر mock provider؛ لا يمكن الحصول على الموقع الحقيقي من client. التسجيل مُوسم كـ fake.  
**Deploy rules:** بانتظار موافقتك ("نشر").

## الحالة
✅ مكتمل — قواعد Firestore معلقة (deploy pending approval)

## الفكرة (حسب توضيحك (كمل من اخر نقطة))
عند اكتشاف mock location:
- **الموظف لا يعرف** (بدون ما knows الuser ان دا حصل).
- التسجيل **لا يُرسل للسيرفر ولا يُسجّل كحضور**.
- في الخلفية يُرسل تنبيه احتيال للإدارة (اسم، متى، موقعه (وهمي)، كل تفاصيله).
- الإدارة تُوبّخ/تحذّر + اتخاذ إجراء (خصم راتب) لاحقًا.
- الـ UI يظهر للموظف "داخل النطاق" (باستخدام موقع mock) لكن عند الضغط "تسجيل" → فشل generic (لا يكشف الكشف).

## ما تم تنفيذه
### Cubit (silent)
- `_emitMockLocationRejection` → emit `AttendanceStatus.error` مع رسالة generic ("Could not verify your location. Please try again in an open area.") — **لا** `mockLocationRejected` status (الذي كان يعرض "تم اكتشافك").
- fire-and-forget `_mockAlertService.submit(...)` (unawaited) — best-effort، لا يمنع/يغير state.
- 3 sites (refreshLocation, _getCurrentLocation ×2) — hoisted `fix`/`position` vars لتسجيل الإحداثيات.

### Admin screen (read-only)
- `MockAlertsView` (`/mockAlerts`) — قائمة تنبيهات + "Show on map" + immutable hint.
- `MockAlertsCubit` + `MockAlertsState` + `MockAlertModel` + `MockAlertService`.
- Drawer row (admin only, offline hidden): `Icons.gpp_maybe_outlined`.

### UI branches removed
- snack branch (`mockLocationRejected` → attendanceMockLocationMessage) removed.
- notice branch (gps_off card) removed → location card يعرض "داخل النطاق" (mock fix).

### Firestore rules (`mockLocationAlerts`)
- create: signed-in && uid==requesterUid && keys hasOnly && sane fields && reportedAt==request.time
- list: isAdmin()
- get/update/delete: false (immutable audit evidence).

## الاختبارات
- `test/attendance/security/` — 8 tests (model toFirestore, service contract, cubit admin/non-admin/failure, coordinates).
- `test/attendance/mock_location_guard_test.dart` — 5 tests (cubit guard silent: status==error + generic message + no writes).

## الملفات
- `lib/features/attendance/security/{model,service,cubit,state,view}/`
- `lib/features/attendance/cubit/attendance_cubit.dart`
- `lib/core/routes/{route_name,app_router}.dart`
- `lib/features/shell/view/widgets/drawer_widgets.dart`
- `firestore.rules`

---
**ملاحظة:** "الموقع الحقيقي" — OS يُعيد الإحداثيات المُحاكاة عبر mock provider؛ لا يمكن الحصول على الموقع الحقيقي من client. التسجيل مُوسم كـ fake. (deploy rules: بانتظار موافقتك)
