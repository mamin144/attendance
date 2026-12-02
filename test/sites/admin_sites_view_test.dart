import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/features/attendance/sites/cubit/sites_cubit.dart';
import 'package:attendance/features/attendance/sites/view/admin_sites_view.dart';

import 'sites_cubit_test.dart' show FakeSiteService, testSite, testUser;
import 'package:attendance/l10n/app_localizations.dart';

/// Phase 1 widget tests: admin sites screen states and form validation.
/// Uses the in-memory FakeSiteService — no Firebase involved.
void main() {
  /// Redesigned surfaces resolve theme extensions, so the harness
  /// provides the real theme plus an initialized ScreenUtil.
  Widget wrapWithAdmin({
    required FakeSiteService service,
    required String role,
  }) {
    final cubit = SitesCubit(
      siteService: service,
      currentUser: testUser(role: role),
    );
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: AdminSitesView(
          user: testUser(role: role),
          sitesCubit: cubit,
        ),
      ),
    );
  }

  group('AdminSitesView', () {
    testWidgets('shows site list for admin', (tester) async {
      final service = FakeSiteService(
        seed: [
          testSite(id: 's1'),
          testSite(id: 's2', isActive: false),
        ],
      );
      addTearDown(service.dispose);

      await tester.pumpWidget(wrapWithAdmin(service: service, role: 'admin'));
      await tester.pumpAndSettle();

      expect(find.text('Site s1'), findsOneWidget);
      expect(find.text('Site s2'), findsOneWidget);
      expect(find.textContaining('Inactive'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('shows empty state when no sites', (tester) async {
      final service = FakeSiteService();
      addTearDown(service.dispose);

      await tester.pumpWidget(wrapWithAdmin(service: service, role: 'admin'));
      await tester.pumpAndSettle();

      expect(find.text('No attendance sites yet'), findsOneWidget);
    });

    testWidgets('non-admin sees access denied and no FAB', (tester) async {
      final service = FakeSiteService(seed: [testSite()]);
      addTearDown(service.dispose);

      await tester.pumpWidget(
        wrapWithAdmin(service: service, role: 'employee'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Only admins can manage attendance sites.'),
        findsOneWidget,
      );
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('Site s1'), findsNothing);
    });

    testWidgets('form validation rejects empty name', (tester) async {
      final service = FakeSiteService();
      addTearDown(service.dispose);

      await tester.pumpWidget(wrapWithAdmin(service: service, role: 'admin'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('Add site'), findsWidgets);

      // Try saving with all fields empty.
      await tester.tap(find.text('Add site').last);
      await tester.pump();

      expect(find.text('Site name is required'), findsOneWidget);
      expect(find.text('Enter a valid latitude (-90 to 90)'), findsOneWidget);
      expect(
        find.text('Enter a valid longitude (-180 to 180)'),
        findsOneWidget,
      );
      expect(service.current, isEmpty);
    });
  });
}
