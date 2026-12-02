import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/routes/app_router.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/features/attendance/review/view/attendance_review_view.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/home/view/home_view.dart';
import 'package:attendance/features/shell/view/app_shell.dart';

/// P7-review router guard tests.
///
/// The admin surface must never be reachable by a non-admin through the
/// router — this is defence in depth only; the Firestore Rules are the
/// real gate. Route builders are invoked but never mounted, so no
/// Firebase/GPS channel is touched.
void main() {
  UserModel user({String role = 'admin', String uid = 'admin-1'}) => UserModel(
    uid: uid,
    name: role == 'admin' ? 'Nadia' : 'Sara',
    email: '$uid@company.com',
    phoneNumber: '01000000001',
    title: 'Rep',
    department: 'HR',
    role: role,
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

  Route<dynamic> reviewRoute(AdminAttendanceReviewArgs args) => AppRouter
      .OnGenerateRoute(
        RouteSettings(name: RouteName.adminAttendanceReview, arguments: args),
      )!;

  group('redirectsNonAdmin (pure decision)', () {
    test('only role=admin passes', () {
      expect(AppRouter.redirectsNonAdmin(user(role: 'admin')), isFalse);
      expect(AppRouter.redirectsNonAdmin(user(role: 'employee')), isTrue);
      expect(AppRouter.redirectsNonAdmin(user(role: 'hr')), isTrue);
      expect(AppRouter.redirectsNonAdmin(user(role: 'manager')), isTrue);
      expect(AppRouter.redirectsNonAdmin(null), isTrue);
    });
  });

  group('adminAttendanceReview route', () {
    testWidgets('an admin reaches the review screen online', (
      WidgetTester tester,
    ) async {
      final built = await buildRoute(
        tester,
        reviewRoute(AdminAttendanceReviewArgs(user: user())),
      );
      expect(built, isA<AttendanceReviewView>());
      expect((built as AttendanceReviewView).user.role, 'admin');
    });

    testWidgets('every non-admin role is diverted to home', (
      WidgetTester tester,
    ) async {
      for (final role in ['employee', 'hr', 'manager']) {
        final built = await buildRoute(
          tester,
          reviewRoute(
            AdminAttendanceReviewArgs(user: user(role: role)),
          ),
        );
        expect(built, isA<HomeView>(), reason: role);
      }
    });

    testWidgets('offline mode diverts even an admin to the offline shell', (
      WidgetTester tester,
    ) async {
      // The offline flag is evaluated first: the restricted shell wins
      // over the privileged screen, exactly like the other admin routes.
      final built = await buildRoute(
        tester,
        reviewRoute(
          AdminAttendanceReviewArgs(user: user(), offlineMode: true),
        ),
      );
      expect(built, isA<AppShell>());
      expect((built as AppShell).offlineMode, isTrue);
    });

    testWidgets('missing or malformed arguments land on the login route', (
      WidgetTester tester,
    ) async {
      final missing = await buildRoute(
        tester,
        AppRouter.OnGenerateRoute(
          const RouteSettings(name: RouteName.adminAttendanceReview),
        ),
      );
      expect(missing, isA<BlocProvider>());

      final malformed = await buildRoute(
        tester,
        AppRouter.OnGenerateRoute(
          const RouteSettings(
            name: RouteName.adminAttendanceReview,
            arguments: 'not-the-args',
          ),
        ),
      );
      expect(malformed, isA<BlocProvider>());
    });
  });
}
