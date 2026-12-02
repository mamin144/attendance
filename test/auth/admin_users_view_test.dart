import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/test_app.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/features/auth/cubit/login_cubit.dart';
import 'package:attendance/features/auth/cubit/users_cubit.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/view/admin_users_view.dart';
import 'package:attendance/features/auth/view/login_view.dart';
import 'package:attendance/l10n/app_localizations.dart';

import 'fake_auth_service.dart' show FakeAuthService, testAuthUser;

/// Admin user management widget tests + public-signup removal proof.
/// Bounded pumps (message auto-dismiss timers, like the other suites).
void main() {
  /// Online stub for the login view's offline-shortcut gate (see
  /// LoginView.isConnected). Constant so it can be a const tear-off.
  Future<bool> online() async => true;

  Widget wrapUsers(UsersCubit cubit, {String role = 'admin'}) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AdminUsersView(
            user: testAuthUser(role: role, uid: 'admin-1'),
            usersCubit: cubit,
          ),
        ),
      ),
    );
  }

  UsersCubit buildUsers(FakeAuthService service, {String role = 'admin'}) =>
      UsersCubit(
        authService: service,
        currentUser: testAuthUser(role: role, uid: 'admin-1'),
      );

  Future<void> settleShort(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('Login has no public signup', () {
    testWidgets('shows admin-provisioning note, no create entry', (
      tester,
    ) async {
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(375, 812),
          minTextAdapt: true,
          builder: (_, _) => MaterialApp(
            theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BlocProvider(
                create: (_) => LoginCubit(
                  authService: FakeAuthService(),
                  resolveCompany: readyCompany,
                ),
                // isConnected is injected so the view never touches the
                // real connectivity channel (its 3s timeout timer cannot
                // complete inside FakeAsync).
                child: LoginView(isConnected: online),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Create one'), findsNothing);
      expect(find.text("Don't have an account?"), findsNothing);
      expect(find.text('Accounts are created by your admin.'), findsOneWidget);
      // Cubit still constructs (login flow intact).
      expect(
        LoginCubit(
          authService: FakeAuthService(),
          resolveCompany: readyCompany,
        ),
        isA<LoginCubit>(),
      );
    });
  });

  group('AdminUsersView', () {
    testWidgets('lists users with identity and marks', (tester) async {
      final service = FakeAuthService(
        users: [
          testAuthUser(uid: 'emp-1', employeeId: 'EMP-1'),
          testAuthUser(uid: 'emp-2', role: 'manager', status: 'inactive'),
        ],
      );
      await tester.pumpWidget(wrapUsers(buildUsers(service)));
      await settleShort(tester);

      expect(find.text('User emp-1'), findsOneWidget);
      expect(find.text('User emp-2'), findsOneWidget);
      expect(find.textContaining('EMP-1'), findsOneWidget);
      expect(find.text('Active'), findsNWidgets(2));
      expect(find.text('Inactive'), findsNWidgets(2));
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('non-admin sees denial, no actions', (tester) async {
      await tester.pumpWidget(
        wrapUsers(
          buildUsers(FakeAuthService(), role: 'employee'),
          role: 'employee',
        ),
      );
      await settleShort(tester);

      expect(find.text('Only admins can manage users.'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('create sheet validates and offers controlled selects', (
      tester,
    ) async {
      await tester.pumpWidget(wrapUsers(buildUsers(FakeAuthService())));
      await settleShort(tester);

      final openSheet = find.byType(FloatingActionButton);
      await tester.ensureVisible(openSheet);
      await tester.pump();
      await tester.tap(openSheet);
      await settleShort(tester);
      expect(find.text('Add user'), findsWidgets);

      // Controlled selectors: role and status only. Department/title are
      // free text now (approved 2026-11-05); phone is optional.
      expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(2));

      final validateButton = find.widgetWithText(FilledButton, 'Create user');
      await tester.ensureVisible(validateButton);
      await tester.pump();
      await tester.tap(validateButton);
      await settleShort(tester);
      expect(find.text('Name is required'), findsOneWidget);
      expect(find.text('Email is required'), findsOneWidget);
    });

    testWidgets('create succeeds and invites', (tester) async {
      final service = FakeAuthService();
      await tester.pumpWidget(wrapUsers(buildUsers(service)));
      await settleShort(tester);

      final fab = find.byType(FloatingActionButton);
      await tester.ensureVisible(fab);
      await tester.pump();
      await tester.tap(fab);
      await settleShort(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full name').first,
        'New Hire',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address').first,
        'hire@mycompany.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone number (optional)').first,
        '01000000002',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Department').first,
        'Operations',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Title').first,
        'Field Coordinator',
      );
      final createButton = find.widgetWithText(FilledButton, 'Create user');
      await tester.ensureVisible(createButton);
      await tester.pump();
      await tester.tap(createButton);
      await settleShort(tester);

      expect(find.text('New Hire'), findsWidgets);
      expect(service.invitesSent, ['hire@mycompany.com']);
    });

    testWidgets('department and title are free text (drop-downs removed)', (
      tester,
    ) async {
      final service = FakeAuthService();
      await tester.pumpWidget(wrapUsers(buildUsers(service)));
      await settleShort(tester);

      final fab = find.byType(FloatingActionButton);
      await tester.ensureVisible(fab);
      await tester.pump();
      await tester.tap(fab);
      await settleShort(tester);

      // Only role and status remain as dropdowns.
      expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(2));

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full name').first,
        'Free Text Hire',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address').first,
        'freetext@mycompany.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone number (optional)').first,
        '01000000009',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Department').first,
        'Wildlife Ops',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Title').first,
        'Field Biologist',
      );

      final createButton = find.widgetWithText(FilledButton, 'Create user');
      // The sheet is taller than the test window: drag to the bottom,
      // then scroll the button into view.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await settleShort(tester);
      await tester.ensureVisible(createButton);
      await settleShort(tester);
      await tester.tap(createButton);
      await settleShort(tester);

      // Arbitrary values outside the old controlled lists persist as-is.
      expect(service.current.single.department, 'Wildlife Ops');
      expect(service.current.single.title, 'Field Biologist');
      expect(service.current.single.phoneNumber, '01000000009');
      expect(service.invitesSent, ['freetext@mycompany.com']);
    });

    testWidgets('edit sheet updates safe fields', (tester) async {
      final service = FakeAuthService(users: [testAuthUser()]);
      await tester.pumpWidget(wrapUsers(buildUsers(service)));
      await settleShort(tester);

      await tester.tap(find.text('User emp-1'));
      await settleShort(tester);
      expect(find.text('Edit user'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full name').first,
        'Renamed',
      );
      final saveButton = find.widgetWithText(FilledButton, 'Save changes');
      await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.ensureVisible(saveButton);
      await tester.pump();
      final btnCenter = tester.getCenter(saveButton);
      await tester.tapAt(btnCenter);
      await settleShort(tester);

      expect(service.current.single.name, 'Renamed');
      expect(find.textContaining('User updated'), findsOneWidget);
    });

    testWidgets('edit preserves a legacy title when untouched', (tester) async {
      final legacy = testAuthUser();
      final service = FakeAuthService(
        users: [
          UserModel(
            uid: legacy.uid,
            name: legacy.name,
            email: legacy.email,
            phoneNumber: legacy.phoneNumber,
            title: 'Senior',
            department: 'Sales',
            role: legacy.role,
            createdAt: legacy.createdAt,
          ),
        ],
      );
      await tester.pumpWidget(wrapUsers(buildUsers(service)));
      await settleShort(tester);

      await tester.tap(find.text('User emp-1'));
      await settleShort(tester);
      expect(find.text('Edit user'), findsOneWidget);
      // Legacy stored value is offered, not silently replaced.
      expect(find.text('Senior'), findsWidgets);

      final saveButton = find.widgetWithText(FilledButton, 'Save changes');
      await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.ensureVisible(saveButton);
      await tester.pump();
      final btnCenter = tester.getCenter(saveButton);
      await tester.tapAt(btnCenter);
      await settleShort(tester);

      expect(service.current.single.title, 'Senior');
      expect(find.textContaining('User updated'), findsOneWidget);
    });

    testWidgets('duplicate employee ID is refused with guidance', (
      tester,
    ) async {
      final service = FakeAuthService(
        users: [testAuthUser(employeeId: 'EMP-1')],
      );
      await tester.pumpWidget(wrapUsers(buildUsers(service)));
      await settleShort(tester);

      final dupFab = find.byType(FloatingActionButton);
      await tester.ensureVisible(dupFab);
      await tester.pump();
      await tester.tap(dupFab);
      await settleShort(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full name').first,
        'Dup',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address').first,
        'dup@mycompany.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone number (optional)').first,
        '01000000002',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Department').first,
        'Operations',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Title').first,
        'Field Coordinator',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Employee ID (optional)').first,
        'EMP-1',
      );
      final dupButton = find.widgetWithText(FilledButton, 'Create user');
      await tester.ensureVisible(dupButton);
      await tester.pump();
      await tester.tap(dupButton);
      await settleShort(tester);

      expect(find.textContaining('Employee ID'), findsWidgets);
      expect(service.current.length, 1);
    });
  });
}
