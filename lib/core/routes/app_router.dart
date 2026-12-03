import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/company/company_session.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/features/auth/view/login_view.dart';
import 'package:attendance/features/auth/view/auth_gate_view.dart';
import 'package:attendance/features/home/view/home_view.dart';
import 'package:attendance/features/shell/view/app_shell.dart';
import 'package:attendance/features/auth/cubit/login_cubit.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/features/attendance/sites/view/admin_sites_view.dart';
import 'package:attendance/features/attendance/tracking/view/tracking_view.dart';
import 'package:attendance/features/attendance/reports/view/reports_view.dart';
import 'package:attendance/features/attendance/review/view/attendance_review_view.dart';
import 'package:attendance/features/attendance/security/view/mock_alerts_view.dart';
import 'package:attendance/features/auth/view/admin_devices_view.dart';
import 'package:attendance/features/auth/view/admin_users_view.dart';
import 'package:attendance/features/dev_tools/location_probe/probe_gate.dart';
import 'package:attendance/features/dev_tools/location_probe/view/location_probe_view.dart';
import 'package:attendance/features/company/view/companies_admin_view.dart';
import 'package:attendance/features/company/view/company_picker_view.dart';

abstract class AppRouter {
  /// The app's single navigator.
  ///
  /// Exposed because the mandatory-update gate lives in `MaterialApp.builder`,
  /// which sits *above* the [Navigator] and therefore cannot reach it through
  /// `Navigator.of(context)`. Nothing else uses this key.
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  /// Company resolution for both entry paths; the owner's last pick is
  /// remembered on this device so the picker is skipped next time.
  static CompanySessionResolver _companySession() => CompanySessionResolver(
    rememberedCompany: OfflineBootstrapService().rememberedCompanyFor,
  );

  static MaterialPageRoute _loginRoute() {
    return MaterialPageRoute(
      builder: (_) => BlocProvider(
        create: (context) => LoginCubit(
          authService: AuthService(),
          resolveCompany: _companySession().resolve,
        ),
        child: const LoginView(),
      ),
    );
  }

  /// Offline guard decision (pure, unit-testable): restricted
  /// destinations reached with an offline-mode flag redirect to the
  /// restricted offline shell instead of opening live server screens.
  /// Online navigation (flag defaults to false) is completely unchanged.
  static bool redirectsOffline(bool offlineMode) => offlineMode;

  /// Admin guard decision (pure, unit-testable): a privileged
  /// destination reached by a non-admin account redirects to that
  /// account's shell instead of opening the privileged surface.
  ///
  /// This is DEFENCE IN DEPTH, not the control. Firestore rules remain
  /// the real enforcement: an employee cannot `list` or `update`
  /// `attendance_review_requests` at the endpoint no matter what the
  /// client renders. Hiding a route that would otherwise always fail
  /// simply avoids a dead end (and avoids leaking the screen shape).
  static bool redirectsNonAdmin(UserModel? user) => user?.isAdmin != true;

  /// Owner guard for the company picker and companies admin (same
  /// defence-in-depth role as [redirectsNonAdmin]; rules enforce it).
  static bool redirectsNonOwner(UserModel? user) => user?.isOwner != true;

  /// The company picker is for the owner and members of several companies.
  static bool redirectsFromPicker(UserModel? user) =>
      user == null || !user.canSwitchCompany;

  /// Non-admin / unauthenticated diversion target for privileged routes.
  static MaterialPageRoute _homeRoute(UserModel user) {
    return MaterialPageRoute(builder: (_) => HomeView(user: user));
  }

  static MaterialPageRoute _offlineShellRoute(UserModel user) {
    return MaterialPageRoute(
      builder: (_) => AppShell(user: user, offlineMode: true),
    );
  }

  static Route<dynamic>? OnGenerateRoute(RouteSettings setting) {
    switch (setting.name) {
      // Session restoration gate: waits for Firebase Auth restoration and
      // either continues a STILL-VALID session into the shell or hands
      // over to the login form (which owns the offline startup check).
      case RouteName.authGate:
        return MaterialPageRoute(builder: (_) => const AuthGateView());

      case RouteName.login:
        return _loginRoute();

      // Debug-only measurement screen. [LocationProbeGate.enabled] is a
      // compile-time constant (`!kReleaseMode`), so in a release build this
      // branch is dead code and no URL can open the probe.
      case RouteName.devLocationProbe:
        if (!LocationProbeGate.enabled) return _loginRoute();
        return MaterialPageRoute(builder: (_) => const LocationProbeView());

      case RouteName.home:
        final args = setting.arguments;
        if (args is! HomeViewArgs) {
          return _loginRoute();
        }
        return MaterialPageRoute(builder: (_) => HomeView(user: args.user));

      case RouteName.appShell:
        final args = setting.arguments;
        if (args is! AppShellArgs) {
          return _loginRoute();
        }
        return MaterialPageRoute(
          builder: (_) =>
              AppShell(user: args.user, offlineMode: args.offlineMode),
        );

      case RouteName.companyPicker:
        final pickerUser = setting.arguments;
        if (pickerUser is! UserModel || redirectsFromPicker(pickerUser)) {
          return _loginRoute();
        }
        return MaterialPageRoute(
          builder: (_) => CompanyPickerView(user: pickerUser),
        );

      case RouteName.companiesAdmin:
        final adminUser = setting.arguments;
        if (adminUser is! UserModel || redirectsNonOwner(adminUser)) {
          return _loginRoute();
        }
        return MaterialPageRoute(
          builder: (_) => CompaniesAdminView(user: adminUser),
        );

      case RouteName.adminSites:
        final siteArgs = setting.arguments;
        if (siteArgs is! AdminSitesArgs) {
          return _loginRoute();
        }
        if (redirectsOffline(siteArgs.offlineMode)) {
          return _offlineShellRoute(siteArgs.user);
        }
        return MaterialPageRoute(
          builder: (_) => AdminSitesView(user: siteArgs.user),
        );

      case RouteName.adminDevices:
        final deviceArgs = setting.arguments;
        if (deviceArgs is! AdminDevicesArgs) {
          return _loginRoute();
        }
        if (redirectsOffline(deviceArgs.offlineMode)) {
          return _offlineShellRoute(deviceArgs.user);
        }
        return MaterialPageRoute(
          builder: (_) => AdminDevicesView(user: deviceArgs.user),
        );

      case RouteName.adminUsers:
        final usersArgs = setting.arguments;
        if (usersArgs is! AdminUsersArgs) {
          return _loginRoute();
        }
        if (redirectsOffline(usersArgs.offlineMode)) {
          return _offlineShellRoute(usersArgs.user);
        }
        return MaterialPageRoute(
          builder: (_) => AdminUsersView(user: usersArgs.user),
        );

      case RouteName.tracking:
        final trackingArgs = setting.arguments;
        if (trackingArgs is! TrackingArgs) {
          return _loginRoute();
        }
        if (redirectsOffline(trackingArgs.offlineMode)) {
          return _offlineShellRoute(trackingArgs.user);
        }
        return MaterialPageRoute(
          builder: (_) => TrackingView(user: trackingArgs.user),
        );

      case RouteName.reports:
        final reportsArgs = setting.arguments;
        if (reportsArgs is! ReportsArgs) {
          return _loginRoute();
        }
        if (redirectsOffline(reportsArgs.offlineMode)) {
          return _offlineShellRoute(reportsArgs.user);
        }
        return MaterialPageRoute(
          builder: (_) => ReportsView(user: reportsArgs.user),
        );

      case RouteName.adminAttendanceReview:
        final reviewArgs = setting.arguments;
        if (reviewArgs is! AdminAttendanceReviewArgs) {
          return _loginRoute();
        }
        if (redirectsOffline(reviewArgs.offlineMode)) {
          return _offlineShellRoute(reviewArgs.user);
        }
        // Defence in depth only: rules are the real admin gate.
        if (redirectsNonAdmin(reviewArgs.user)) {
          return _homeRoute(reviewArgs.user);
        }
        return MaterialPageRoute(
          builder: (_) => AttendanceReviewView(user: reviewArgs.user),
        );

      case RouteName.mockAlerts:
        final alertsArgs = setting.arguments;
        if (alertsArgs is! MockAlertsArgs) {
          return _loginRoute();
        }
        if (redirectsOffline(alertsArgs.offlineMode)) {
          return _offlineShellRoute(alertsArgs.user);
        }
        // Defence in depth only: rules are the real admin gate.
        if (redirectsNonAdmin(alertsArgs.user)) {
          return _homeRoute(alertsArgs.user);
        }
        return MaterialPageRoute(
          builder: (_) => MockAlertsView(user: alertsArgs.user),
        );

      default:
        return _loginRoute();
    }
  }
}
