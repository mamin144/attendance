import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/test_app.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/features/attendance/offline/offline_policy.dart';
import 'package:attendance/features/auth/cubit/login_cubit.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/features/auth/view/login_view.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// P1 login-view tests: wiring only (startup gate, session recording,
/// navigation). No SQLite/FFI here: `testWidgets` runs inside FakeAsync
/// where real FFI calls never complete, so the view receives an
/// in-memory spy bootstrap. Real persistence paths are covered by
/// `offline_bootstrap_test.dart` (plain unit tests, real async).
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

  group('LoginView offline startup', () {
    testWidgets('ineligible startup stays on login silently', (tester) async {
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

      expect(find.text('Welcome back'), findsOneWidget);
      expect(navigated, isEmpty);
    });

    testWidgets('eligible startup navigates once to the offline shell', (
      tester,
    ) async {
      final navigated = <String>[];
      final cubit = LoginCubit(
        resolveCompany: readyCompany,
        authService: _FakeSignInService(user: user()),
      );
      addTearDown(cubit.close);
      final boot = _SpyBootstrap(
        decision: OfflineStartupDecision.eligible(
          user(),
          siteFreshness: SiteCacheFreshness.fresh,
          staleCacheAllowed: false,
        ),
      );
      await tester.pumpWidget(
        wrap(cubit: cubit, boot: boot, navigated: navigated),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      // Rebuilds must not navigate again.
      await tester.pumpWidget(
        wrap(cubit: cubit, boot: boot, navigated: navigated),
      );
      await tester.pump();

      expect(navigated, ['shell:true']);
      expect(find.text('STUB SHELL'), findsOneWidget);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('LoginView session recording', () {
    testWidgets('successful login records the session and goes online', (
      tester,
    ) async {
      final navigated = <String>[];
      final cubit = LoginCubit(
        resolveCompany: readyCompany,
        authService: _FakeSignInService(user: user()),
      );
      addTearDown(cubit.close);
      final boot = _SpyBootstrap(
        decision: OfflineStartupDecision.denied(OfflineDenyReason.noSession),
      );
      await tester.pumpWidget(
        wrap(cubit: cubit, boot: boot, navigated: navigated),
      );
      await tester.pump();

      await signInThroughForm(tester);

      expect(navigated, ['shell:false']);
      expect(boot.recordCalls, 1);
      expect(boot.refreshCalls, 1);
      expect(boot.recordedUid, 'emp-1');
    }, timeout: const Timeout(Duration(minutes: 2)));

    testWidgets('failed login records nothing and stays', (tester) async {
      final navigated = <String>[];
      final cubit = LoginCubit(
        resolveCompany: readyCompany,
        authService: _FakeSignInService(user: user(), fail: true),
      );
      addTearDown(cubit.close);
      final boot = _SpyBootstrap(
        decision: OfflineStartupDecision.denied(OfflineDenyReason.noSession),
      );
      await tester.pumpWidget(
        wrap(cubit: cubit, boot: boot, navigated: navigated),
      );
      await tester.pump();

      await signInThroughForm(tester);

      expect(navigated, isEmpty);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(boot.recordCalls, 0);
      expect(boot.refreshCalls, 0);
    });

    testWidgets('online cold start with an eligible session stays on login', (
      tester,
    ) async {
      // The reported trap: the offline shortcut used to fire on local
      // eligibility alone, so a cached session dropped the user into the
      // restricted shell on EVERY launch -- including fully online ones,
      // which is why killing the app never helped.
      final navigated = <String>[];
      final cubit = LoginCubit(
        authService: _FakeSignInService(user: user()),
        resolveCompany: readyCompany,
      );
      addTearDown(cubit.close);
      final boot = _SpyBootstrap(
        decision: OfflineStartupDecision.eligible(
          user(),
          siteFreshness: SiteCacheFreshness.fresh,
          staleCacheAllowed: false,
        ),
      );

      await tester.pumpWidget(
        wrap(cubit: cubit, boot: boot, navigated: navigated, online: true),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Eligible locally, connected: no forced navigation at all.
      expect(navigated, isEmpty);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Remember me'), findsOneWidget);
    });

    testWidgets('offline cold start still takes the restricted shortcut', (
      tester,
    ) async {
      final navigated = <String>[];
      final cubit = LoginCubit(
        authService: _FakeSignInService(user: user()),
        resolveCompany: readyCompany,
      );
      addTearDown(cubit.close);
      final boot = _SpyBootstrap(
        decision: OfflineStartupDecision.eligible(
          user(),
          siteFreshness: SiteCacheFreshness.fresh,
          staleCacheAllowed: false,
        ),
      );

      await tester.pumpWidget(
        wrap(cubit: cubit, boot: boot, navigated: navigated, online: false),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(navigated, ['shell:true']);
    });

    testWidgets('remember me is on by default and is forwarded', (
      tester,
    ) async {
      final navigated = <String>[];
      final service = _FakeSignInService(user: user());
      final cubit = LoginCubit(
        authService: service,
        resolveCompany: readyCompany,
      );
      addTearDown(cubit.close);
      final boot = _SpyBootstrap(
        decision: OfflineStartupDecision.denied(OfflineDenyReason.noSession),
      );
      await tester.pumpWidget(
        wrap(cubit: cubit, boot: boot, navigated: navigated),
      );
      await tester.pump();

      // Visible, labelled, and ON by default (personal work phone).
      expect(find.text('Remember me'), findsOneWidget);
      expect(find.text('Stay signed in on this phone.'), findsOneWidget);
      final initial = tester.widget<Switch>(find.byType(Switch));
      expect(initial.value, isTrue);

      await signInThroughForm(tester);
      expect(service.lastRememberMe, isTrue);
    });

    testWidgets('turning remember me off is forwarded to the service', (
      tester,
    ) async {
      final navigated = <String>[];
      final service = _FakeSignInService(user: user());
      final cubit = LoginCubit(
        authService: service,
        resolveCompany: readyCompany,
      );
      addTearDown(cubit.close);
      final boot = _SpyBootstrap(
        decision: OfflineStartupDecision.denied(OfflineDenyReason.noSession),
      );
      await tester.pumpWidget(
        wrap(cubit: cubit, boot: boot, navigated: navigated),
      );
      await tester.pump();

      await tester.tap(find.byType(Switch));
      await tester.pump();

      // The helper text swaps to the shared-device meaning.
      expect(find.text('Ask for the password every time.'), findsOneWidget);

      await signInThroughForm(tester);
      expect(service.lastRememberMe, isFalse);
    });
  });
}

/// In-memory bootstrap double: records wiring calls without SQLite.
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
  _FakeSignInService({required this.user, this.fail = false}) : super();

  final UserModel user;
  final bool fail;

  /// Records the remember-me choice so the view wiring is testable.
  bool? lastRememberMe;

  @override
  Future<UserModel> signIn({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    lastRememberMe = rememberMe;
    if (fail) throw AppException(message: 'Invalid credentials.');
    return user;
  }
}
