import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/test_app.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/features/attendance/offline/offline_policy.dart';
import 'package:attendance/features/auth/cubit/login_cubit.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/features/auth/view/login_view.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// Branding tests (2026-10 identity update): the login screen shows the
/// exact company name and the new check mark, the outdated organization
/// branding is gone, and the login behaviour (validation, sign-in,
/// navigation) is unchanged.
///
/// Scaffold mirrors `offline_login_view_test.dart`: FakeAsync-safe fakes,
/// no SQLite/FFI.
void main() {
  // Offline work always belongs to a company (sessions record it).
  setUp(() => CompanyScope.set(id: 'A', name: 'Co A'));
  tearDown(CompanyScope.clear);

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

  Widget wrap({
    required LoginCubit cubit,
    required OfflineBootstrapService boot,
    required List<String> navigated,
    bool online = false,
  }) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        onGenerateRoute: (settings) {
          if (settings.name == RouteName.appShell) {
            final args = settings.arguments as AppShellArgs;
            navigated.add('shell:${args.offlineMode}');
            return MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('STUB SHELL')),
            );
          }
          return null;
        },
        home: BlocProvider<LoginCubit>.value(
          value: cubit,
          child: LoginView(bootstrap: boot, isConnected: () async => online),
        ),
      ),
    );
  }

  Future<void> signInThroughForm(WidgetTester tester) async {
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'sara@company.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your password'),
      'secret123',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> pumpLogin(WidgetTester tester) async {
    final cubit = LoginCubit(
      authService: _FakeSignInService(user: user()),
      resolveCompany: readyCompany,
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      wrap(
        cubit: cubit,
        boot: _SpyBootstrap(
          decision: OfflineStartupDecision.denied(OfflineDenyReason.noSession),
        ),
        navigated: <String>[],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('login screen branding', () {
    testWidgets('shows the exact company name `Attendance`', (tester) async {
      await pumpLogin(tester);

      expect(find.text('Attendance'), findsOneWidget);
    });

    testWidgets('outdated organization branding is fully absent', (
      tester,
    ) async {
      await pumpLogin(tester);

      expect(find.textContaining('Group'), findsNothing);
      expect(find.textContaining('جروب'), findsNothing);
      // The old monogram mark must be gone with it.
      expect(find.text('M'), findsNothing);
    });

    testWidgets('brand mark renders a check icon on the primary mark box', (
      tester,
    ) async {
      await pumpLogin(tester);

      // The 44×44 mark: a Container whose child is the check icon.
      final containerFinder = find.byWidgetPredicate(
        (w) => w is Container && w.constraints?.maxWidth == 44,
      );
      expect(containerFinder, findsOneWidget);
      final check = find.descendant(
        of: containerFinder,
        matching: find.byIcon(Icons.check),
      );
      expect(check, findsOneWidget);
    });

    testWidgets('sign-in navigation is unchanged with the new branding', (
      tester,
    ) async {
      final navigated = <String>[];
      final cubit = LoginCubit(
        authService: _FakeSignInService(user: user()),
        resolveCompany: readyCompany,
      );
      addTearDown(cubit.close);
      await tester.pumpWidget(
        wrap(
          cubit: cubit,
          boot: _SpyBootstrap(
            decision: OfflineStartupDecision.denied(
              OfflineDenyReason.noSession,
            ),
          ),
          navigated: navigated,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Attendance'), findsOneWidget);

      await signInThroughForm(tester);

      expect(navigated, ['shell:false']);
      expect(find.text('STUB SHELL'), findsOneWidget);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}

/// In-memory bootstrap double (same shape as `offline_login_view_test.dart`).
class _SpyBootstrap extends OfflineBootstrapService {
  _SpyBootstrap({this.decision}) : super();

  final OfflineStartupDecision? decision;
  int recordCalls = 0;
  int refreshCalls = 0;
  String? recordedUid;
  bool? recordedRememberMe;

  @override
  Future<bool> recordLoginSession(
    UserModel user, {
    bool rememberMe = true,
  }) async {
    recordCalls++;
    recordedUid = user.uid;
    recordedRememberMe = rememberMe;
    return true;
  }

  @override
  Future<bool> rememberMeEnabled() async => true;

  @override
  Future<SiteRefreshOutcome> refreshSiteCache() async {
    refreshCalls++;
    return const SiteRefreshOutcome(refreshed: true, count: 1, dropped: 0);
  }

  @override
  Future<OfflineStartupDecision> evaluateStartup() async {
    return decision ??
        OfflineStartupDecision.denied(OfflineDenyReason.noSession);
  }
}

class _FakeSignInService extends AuthService {
  _FakeSignInService({required this.user}) : super();

  final UserModel user;

  @override
  Future<UserModel> signIn({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    return user;
  }
}
