# بند 4 — تحسين دقة GPS + تقرير (نسبة مئوية)

## الحالة
✅ مكتمل

## الفكرة
تحسين جلب الموقع (best-of-5 readings) وتقرير دقة (±X m + Y% دقة).

## ما تم تنفيذه
- Multi-reading GPS provider: best-of-5 (اختيار reading with best accuracy).
- UI accuracy percent: `GPS accuracy: ±X m (Y% accurate)` / `دقة GPS: ±X م (Y% دقة)`.
  - **Y% = نسبة الدقة** (accuracy ratio): كلما ارتفعت، كانت الدقة أفضل (خطأ أقل). 100% = خطأ 0m (مثالي). 0% = خطأ 50m (حد الـ gate).
- Re-applied after a lost edit (verified).

## الاختبارات
- `test/attendance/attendance_tab_test.dart` — 9/9 green.

## الملفات
- `lib/features/attendance/cubit/attendance_cubit.dart` (provider + accuracy)
- `lib/features/attendance/view/attendance_tab.dart` (UI percent)
- `lib/l10n/app_{en,ar}.arb` (label clarified)

---
**تاريخ:** 2026-11-15

## الحالة
✅ مكتمل

## الفكرة
تحسين جلب الموقع (best-of-N readings) وتقرير دقة (±X m + Y% من gate 50m).

## ما تم تنفيذه
- Multi-reading GPS provider: best-of-5 (اختيار reading with best accuracy).
- UI accuracy percent: `GPS accuracy: ±X m (Y%)` / `دقة GPS: ±X م (Y%)` (percent of 50m gate).
- Re-applied after a lost edit (verified).

## الاختبارات
- `test/attendance/attendance_tab_test.dart` (9/9) — includes accuracy display.

## الملفات
- `lib/features/attendance/cubit/attendance_cubit.dart` (provider + accuracy)
- `lib/features/attendance/view/attendance_tab.dart` (UI percent)

---
**تاريخ:** 2026-11-15
