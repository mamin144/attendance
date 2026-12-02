# بند 5 — ربط موظف بـ Site محدد (per-user site binding)

## الحالة
✅ مكتمل (enforcement + admin UI)

## الفكرة
تحديد أي sites يمكن للموظف تسجيل الحضور/الانصراف فيها (بدلاً من "أقرب موقع"). دعم أكثر من site لموظف. خيار "أي مكان" (empty = anywhere) للحفاظ على السلوك الحالي.

## ما تم تنفيذه
### Enforcement (موجود + محدّث)
- `UserModel.assignedSiteIds` (list).
- `previewNearestSite` / `resolveNearestSite`: if `allowedSiteIds` empty → all sites (free choice); else filter.
- `attendance_cubit`: passes `_allowedSiteIds` (cached, refreshed from Firestore on `refreshLocation` and before every punch) — so an admin assignment takes effect **without re-login**.

### Admin UI (جديد)
- في `_UsersTable` (admin users view): IconButton "Assign sites" (Icons.place_outlined) بجانب edit.
- Dialog with CheckboxListTile for each active site + Done/Cancel.
- Calls `usersCubit.updateUser(uid, assignedSiteIds: picked)`.
- `AuthService.updateManagedUser` + `UsersCubit.updateUser` + `createUser` accept `assignedSiteIds`.
- `FakeAuthService` updated for tests.

## الاختبارات
- `test/auth/user_provisioning_test.dart`, `user_binding_model_test.dart`.
- `test/auth/admin_users_view_test.dart` — 9/9 green.

## الملفات
- `lib/features/auth/model/user_model.dart`
- `lib/features/auth/service/auth_service.dart`
- `lib/features/auth/cubit/users_cubit.dart`
- `lib/features/auth/view/admin_users_view.dart`
- `lib/features/attendance/service/attendance_service.dart`
- `lib/features/attendance/cubit/attendance_cubit.dart`
- `test/auth/fake_auth_service.dart`

---
**تاريخ:** 2026-11-15

## الحالة
✅ مكتمل (foundational)

## الفكرة
تحديد أي sites يمكن للموظف تسجيل الحضور/الانصراف فيها (بدلاً من "أقرب موقع"). دعم أكثر من site لموظف.

## ما تم تنفيذه
- `UserModel.assignedSiteIds` (list).
- Enforcement (online + offline): فقط sites المُخصصة.
- Admin UI في admin_users_view / sites view.

## الاختبارات
- `test/auth/user_provisioning_test.dart`, `test/auth/user_binding_model_test.dart`.

## الملفات
- `lib/features/auth/model/user_model.dart`
- `lib/features/attendance/cubit/attendance_cubit.dart` (matchedSite logic)
- `lib/features/attendance/service/attendance_service.dart`

---
**تاريخ:** 2026-11-15
