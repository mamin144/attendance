# بند 7 — Loading state + animation

## الحالة
✅ مكتمل

## الفكرة
إضافة loading state لأي حدث (خاصة check-in/out): عند الضغط، الـ buttons تُعطّل + overlay (animation) يظهر لحد ما الموقع يتجاب.

## ما تم تنفيذه
- dependency `lottie: ^3.1.0` (pubspec.yaml) + asset `assets/lottie/loading.json`.
- `_LoadingOverlay`: full-screen overlay (showDialog barrierDismissible:false) during check-in/out.
- `_ActionStack`: `onPressed: isLoading ? null` (غلق البوتنز لحد ما الموقع يتجاب).
- `isLoading = status == loadingLocation || savingOffline`.
- **ملاحظة:** Lottie file (loading.json) كان فارغًا (layers: []) → استُبدل بـ `CircularProgressIndicator` (موثوق ومرئي). Package يبقى (harmless).

## الاختبارات
- `test/attendance/attendance_tab_test.dart` — 9/9 green.

## الملفات
- `pubspec.yaml` (+lottie)
- `assets/lottie/loading.json`
- `lib/features/attendance/view/attendance_tab.dart`

---
**تاريخ:** 2026-11-15

## الحالة
✅ مكتمل

## الفكرة
إضافة loading state لأي حدث (خاصة check-in/out): عند الضغط، الصفحة تتقفل + animation (Lottie).

## ما تم تنفيذه
- dependency `lottie: ^3.1.0` (pubspec.yaml).
- `assets/lottie/loading.json` registered.
- `_LoadingOverlay` full-screen during check-in/out.
- `loadingLocation` Stack overlay in attendance_tab.

## الاختبارات
- `test/attendance/attendance_tab_test.dart` — 9/9 green.

## الملفات
- `pubspec.yaml` (+lottie)
- `assets/lottie/loading.json`
- `lib/features/attendance/view/attendance_tab.dart`

---
**تاريخ:** 2026-11-15
