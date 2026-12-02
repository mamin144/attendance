import 'package:attendance/features/auth/model/user_model.dart';

abstract class RouteName {
  static const String splash = '/';
  static const String login = '/Login';
  static const String authGate = '/authGate';
  static const String signup = '/SignUp';
  static const String forgetPassword = '/ForgetPassword';
  static const String layout = '/layoutView';
  static const String addEvent = '/addEvent';
  static const String home = '/home';
  static const String appShell = '/app';
  static const String favorite = '/favorite';
  static const String viewDetails = '/viewDetails';
  static const String editEvent = '/editEvent';
  static const String theme = '/theme';
  static const String onBoarding = '/onBoarding';
  static const String adminSites = '/adminSites';
  static const String adminDevices = '/adminDevices';
  static const String adminUsers = '/adminUsers';
  static const String tracking = '/tracking';
  static const String reports = '/reports';
  static const String adminAttendanceReview = '/adminAttendanceReview';
  static const String mockAlerts = '/mockAlerts';

  /// Debug-only measurement screen. Registered behind
  /// `LocationProbeGate.enabled`, which is constant-false in release, so a
  /// release build has no route to it at all.
  static const String devLocationProbe = '/dev/locationProbe';
  static const String companyPicker = '/companyPicker';
  static const String companiesAdmin = '/companiesAdmin';
}

/// Phase visibility flags (reversible, no code deletion).
///
/// Phase 2 runs an attendance-focused shell: Login + Attendance only.
/// [fullWorkspace] = false hides Feed/Tasks/Profile tabs and the drawer
/// Workspace + Chat sections while keeping every feature implemented.
/// Flip to true to restore the full workspace. Firestore rules (not UI)
/// remain the real authorization enforcement.
abstract class FeatureFlags {
  static const bool fullWorkspace = false;

  /// Temporary visibility gates (reversible, no code deletion).
  ///
  /// Leaves is hidden from every role until it is approved for release.
  /// Overtime was released on 2026-11-30 (build 4). Hidden screens keep
  /// their full implementation in the tree, so flipping a flag restores
  /// the entry point with no other change.
  ///
  /// This is a UI gate, not an authorization boundary: the corresponding
  /// Firestore collections are still readable/writable by their rules.
  static const bool overtime = true;
  static const bool leaves = false;
}

class HomeViewArgs {
  final UserModel user;

  HomeViewArgs({required this.user});
}

class AppShellArgs {
  final UserModel user;

  /// True when the shell was entered through the guarded offline route.
  /// Defaults to false so existing online navigation is unchanged.
  final bool offlineMode;

  AppShellArgs({required this.user, this.offlineMode = false});
}

class AdminSitesArgs {
  final UserModel user;
  final bool offlineMode;

  AdminSitesArgs({required this.user, this.offlineMode = false});
}

class AdminDevicesArgs {
  final UserModel user;
  final bool offlineMode;

  AdminDevicesArgs({required this.user, this.offlineMode = false});
}

class AdminUsersArgs {
  final UserModel user;
  final bool offlineMode;

  AdminUsersArgs({required this.user, this.offlineMode = false});
}

class TrackingArgs {
  final UserModel user;
  final bool offlineMode;

  TrackingArgs({required this.user, this.offlineMode = false});
}

class ReportsArgs {
  final UserModel user;
  final bool offlineMode;

  ReportsArgs({required this.user, this.offlineMode = false});
}

class AdminAttendanceReviewArgs {
  final UserModel user;
  final bool offlineMode;

  AdminAttendanceReviewArgs({required this.user, this.offlineMode = false});
}

class MockAlertsArgs {
  final UserModel user;
  final bool offlineMode;

  MockAlertsArgs({required this.user, this.offlineMode = false});
}
