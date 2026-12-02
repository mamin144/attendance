import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/routes/app_router.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/shell/view/app_shell.dart';

/// P1 router tests: offline-mode flags and guard decisions.
///
/// Route builders are invoked but never mounted, so no GPS/Firestore
/// channel is touched: assertions inspect the constructed widget.
void main() {
  UserModel user() => UserModel(
    uid: 'emp-1',
    name: 'Sara',
    email: 'sara@company.com',
    phoneNumber: '01000000001',
    title: 'Rep',
    department: 'HR',
    role: 'employee',
    createdAt: Timestamp.now(),
    boundDeviceId: 'android:abc123',
  );

  /// Builds (without mounting) the widget a route would show.
  Future<Widget> buildRoute(
    WidgetTester tester,
    Route<dynamic>? route,
  ) async {
    expect(route, isA<MaterialPageRoute>());
    late Widget built;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            built = (route! as MaterialPageRoute).builder(context);
            return const SizedBox();
          },
        ),
      ),
    );
    // The generated route is never installed on a Navigator in this test,
    // so the framework would never hand it a dispose — release it manually
    // or its internal notifiers (animations, route state) fail the leak
    // tracker at tearDownAll. Route.dispose is framework-protected by
    // design; this buildRoute helper is exactly the leg-owner the analyzer
    // warning targets.
    // ignore: invalid_use_of_protected_member
    route!.dispose();
    return built;
  }

  group('offlineMode defaults (online path unchanged)', () {
    test('all args default to online', () {
      final u = user();
      expect(AppShellArgs(user: u).offlineMode, isFalse);
      expect(AdminSitesArgs(user: u).offlineMode, isFalse);
      expect(AdminDevicesArgs(user: u).offlineMode, isFalse);
      expect(AdminUsersArgs(user: u).offlineMode, isFalse);
      expect(TrackingArgs(user: u).offlineMode, isFalse);
      expect(ReportsArgs(user: u).offlineMode, isFalse);
    });

    test('redirectsOffline mirrors the flag', () {
      expect(AppRouter.redirectsOffline(false), isFalse);
      expect(AppRouter.redirectsOffline(true), isTrue);
    });
  });

  group('offline guards redirect to the restricted shell', () {
    testWidgets('appShell honors the offline flag', (WidgetTester tester) async {
      final online = await buildRoute(
        tester,
        AppRouter.OnGenerateRoute(
          RouteSettings(
            name: RouteName.appShell,
            arguments: AppShellArgs(user: user()),
          ),
        ),
      );
      expect(online, isA<AppShell>());
      expect((online as AppShell).offlineMode, isFalse);

      final offline = await buildRoute(
        tester,
        AppRouter.OnGenerateRoute(
          RouteSettings(
            name: RouteName.appShell,
            arguments: AppShellArgs(user: user(), offlineMode: true),
          ),
        ),
      );
      expect(offline, isA<AppShell>());
      expect((offline as AppShell).offlineMode, isTrue);
    });

    testWidgets('restricted destinations redirect when offline', (
      WidgetTester tester,
    ) async {
      final u = user();
      final cases = <String, Object>{
        RouteName.tracking: TrackingArgs(user: u, offlineMode: true),
        RouteName.reports: ReportsArgs(user: u, offlineMode: true),
        RouteName.adminSites: AdminSitesArgs(user: u, offlineMode: true),
        RouteName.adminDevices: AdminDevicesArgs(user: u, offlineMode: true),
        RouteName.adminUsers: AdminUsersArgs(user: u, offlineMode: true),
      };
      for (final entry in cases.entries) {
        final built = await buildRoute(
          tester,
          AppRouter.OnGenerateRoute(
            RouteSettings(name: entry.key, arguments: entry.value),
          ),
        );
        expect(built, isA<AppShell>(), reason: entry.key);
        expect(
          (built as AppShell).offlineMode,
          isTrue,
          reason: entry.key,
        );
      }
    });
  });
}
