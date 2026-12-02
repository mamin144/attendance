import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/features/auth/cubit/devices_cubit.dart';
import 'package:attendance/features/auth/view/admin_devices_view.dart';
import 'package:attendance/l10n/app_localizations.dart';

import 'fake_auth_service.dart' show FakeAuthService, testAuthUser;

/// Phase 3 widget tests: directory states and unbind confirmation.
/// Uses bounded pumps (the cubit auto-dismisses messages on a timer).
void main() {
  /// Redesigned surfaces resolve theme extensions, so the harness
  /// provides the real theme plus an initialized ScreenUtil.
  Widget wrap(DevicesCubit cubit, {String role = 'admin'}) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AdminDevicesView(
            user: testAuthUser(role: role, uid: 'admin-1'),
            devicesCubit: cubit,
          ),
        ),
      ),
    );
  }

  DevicesCubit buildCubit(FakeAuthService service, {String role = 'admin'}) {
    return DevicesCubit(
      authService: service,
      currentUser: testAuthUser(role: role, uid: 'admin-1'),
    );
  }

  Future<void> settleShort(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('AdminDevicesView', () {
    testWidgets('shows users with binding status', (tester) async {
      final service = FakeAuthService(
        users: [
          testAuthUser(
            uid: 'emp-1',
            boundDeviceId: 'android:a',
            boundDeviceLabel: 'Pixel 8',
          ),
          testAuthUser(uid: 'emp-2'),
        ],
      );
      final cubit = buildCubit(service);

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      expect(find.text('User emp-1'), findsOneWidget);
      expect(find.text('User emp-2'), findsOneWidget);
      expect(find.textContaining('Pixel 8'), findsOneWidget);
      expect(find.text('No device bound'), findsOneWidget);
      expect(find.text('Unbind'), findsOneWidget);
    });

    testWidgets('search filters the directory client-side (item 10)', (
      tester,
    ) async {
      final service = FakeAuthService(
        users: [
          testAuthUser(
            uid: 'emp-1',
            boundDeviceId: 'android:a',
            boundDeviceLabel: 'Pixel 8',
          ),
          testAuthUser(uid: 'emp-2'),
        ],
      );
      final cubit = buildCubit(service);

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tester.enterText(find.byType(TextField), 'emp-2');
      await settleShort(tester);

      expect(find.text('User emp-2'), findsOneWidget);
      expect(find.text('User emp-1'), findsNothing);

      // Search also matches the bound device label.
      await tester.enterText(find.byType(TextField), 'pixel');
      await settleShort(tester);

      expect(find.text('User emp-1'), findsOneWidget);
      expect(find.text('User emp-2'), findsNothing);

      // No match at all → inline hint, not a blank screen.
      await tester.enterText(find.byType(TextField), 'nobody');
      await settleShort(tester);

      expect(find.text('No users match these filters'), findsOneWidget);
    });

    test('visibleUsers matches name/email/id/department/title/device', () {
      final u1 = testAuthUser(uid: 'emp-1', employeeId: 'EMP-1');
      final u2 = testAuthUser(
        uid: 'emp-2',
        boundDeviceId: 'android:a',
        boundDeviceLabel: 'Pixel 8',
      );
      final state = DevicesState(users: [u1, u2]);

      final visible = state.copyWith(query: 'emp-1').visibleUsers;
      expect(visible, hasLength(1));
      expect(visible.first.uid, 'emp-1');

      final byDevice = state.copyWith(query: 'pixel').visibleUsers;
      expect(byDevice, hasLength(1));
      expect(byDevice.first.uid, 'emp-2');

      expect(state.copyWith(query: 'sales').visibleUsers, hasLength(2));
      expect(state.copyWith(query: '').visibleUsers, hasLength(2));
    });

    testWidgets('empty directory shows empty state', (tester) async {
      final cubit = buildCubit(FakeAuthService());
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      expect(find.text('No users found.'), findsOneWidget);
    });

    testWidgets('non-admin sees access denied', (tester) async {
      final cubit = buildCubit(
        FakeAuthService(users: [testAuthUser()]),
        role: 'employee',
      );

      await tester.pumpWidget(wrap(cubit, role: 'employee'));
      await settleShort(tester);

      expect(find.text('Only admins can manage devices.'), findsOneWidget);
      expect(find.text('Unbind'), findsNothing);
    });

    testWidgets('unbind asks for confirmation then succeeds', (tester) async {
      final service = FakeAuthService(
        users: [testAuthUser(boundDeviceId: 'android:a')],
      );
      final cubit = buildCubit(service);

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tester.tap(find.text('Unbind'));
      await settleShort(tester);

      // Confirmation dialog, not an instant destructive action.
      expect(find.text('Unbind device?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Unbind'));
      await settleShort(tester);

      expect(find.textContaining('Device unbound'), findsOneWidget);
      expect(service.current.first.hasBoundDevice, isFalse);
    });
  });
}
