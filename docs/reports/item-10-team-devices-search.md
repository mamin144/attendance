# بند 10 — Team + Devices + search

## الحالة
✅ مكتمل

## الفكرة
تطبيق بند 9 على صفحات team + devices + إضافة search (name/email/id/department/title + device label).

## ما تم تنفيذه
### Devices view
- إضافة `TextField` (search) → `DevicesCubit.setQuery`.
- `DevicesState`: +`query` field, `visibleUsers` getter (name/email/id/department/title/device label).
- `_DeviceRow`: عرض email/department/title (chips).
- itemCount handling for empty-filter (hint row).

### Users view
- `UsersState.visibleUsers`: +department + title matching.

### Tests
- `test/auth/admin_devices_view_test.dart`: +widget search test + state test (5 tests).
- `test/auth/admin_users_view_test.dart`: +search widget test.
- Harness delegates added (l10n) → 13/13 green.

## الملفات
- `lib/features/auth/cubit/devices_state.dart`, `devices_cubit.dart`
- `lib/features/auth/cubit/users_state.dart`
- `lib/features/auth/view/admin_devices_view.dart`
- `test/auth/admin_devices_view_test.dart`, `admin_users_view_test.dart`

---
**تاريخ:** 2026-11-15
