import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:attendance/core/company/company_session.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/offline/connectivity_probe.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/features/auth/service/device_identity.dart';

/// User-facing messages shared by every session-invalidation surface
/// (restore gate, shell watcher, sync engine, capture pre-check) so the
/// wording stays consistent no matter which guard fires first.
abstract class SessionMessages {
  /// The administrator cleared this device's binding (authorized unbind).
  /// Re-signing in explicitly is the documented recovery (first-binding
  /// claim), which is why the message tells the user to sign in again
  /// instead of only directing them to the admin.
  static const bindingReset =
      'This device\'s link was reset by your administrator. '
      'Please sign in again to link this device.';

  /// The binding now belongs to a different device (rebound after this
  /// session started). Same wording as the login-time mismatch denial.
  static const bindingOtherDevice =
      'This account is linked to another device. '
      'Please contact your administrator to reset it.';

  /// Restoration ran but a required validation could not complete
  /// (profile read, identity read, or connectivity lied). The session is
  /// never trusted without full validation, so the user is routed to the
  /// login form with an explicit reason instead of a silent loop.
  static const restoreCheckFailed =
      'Could not verify your saved sign-in. Please sign in again.';

  /// The sync engine detected that this device no longer holds the
  /// binding (server truth), so queued events will not upload from here.
  static const sessionInvalidated =
      'This device can no longer sync: its session was reset. '
      'Please sign in again.';
}

/// What the app should do after waiting for Firebase Auth restoration.
enum SessionRestoreVerdict {
  /// No restored Firebase session: show the login form (normal path).
  signedOut,

  /// A Firebase session WAS restored but the device is offline: the
  /// binding cannot be re-validated online, so hand over to the login
  /// screen, whose existing OFFLINE startup check grants the restricted
  /// shell when the cached session is locally eligible. Never routes
  /// into the online shell on unvalidated state.
  restoredOffline,

  /// A restored session whose profile is present, account active, and
  /// device binding still points at THIS device: continue into the shell.
  restored,

  /// Signed in as the owner: pick a company before the shell.
  needsCompany,

  /// The restored session is no longer valid for this device (binding
  /// cleared by an admin unbind, rebound to another device, or the
  /// account was deactivated): sign out with an actionable message.
  /// This is the "never silently reclaim a revoked session" rule: the
  /// binding can only be re-claimed through an explicit new login.
  invalidated,

  /// Restoration could not be completed (profile/identity failure). The
  /// Firebase session is left intact (a transient failure must not
  /// destroy a valid session) but the app NEVER routes into the shell
  /// without full validation: the user lands on the login form with an
  /// explicit reason.
  failed,
}

/// Result of one restoration attempt. [user] is set only for
/// [SessionRestoreVerdict.restored]; [message] carries the user-facing
/// text for [SessionRestoreVerdict.invalidated] and `failed`.
class SessionRestoreResult {
  final SessionRestoreVerdict verdict;
  final UserModel? user;
  final String? message;

  const SessionRestoreResult._(this.verdict, {this.user, this.message});

  const SessionRestoreResult.signedOut()
    : this._(SessionRestoreVerdict.signedOut);
  const SessionRestoreResult.restoredOffline()
    : this._(SessionRestoreVerdict.restoredOffline);
  const SessionRestoreResult.restored(UserModel user)
    : this._(SessionRestoreVerdict.restored, user: user);
  const SessionRestoreResult.needsCompany(UserModel user)
    : this._(SessionRestoreVerdict.needsCompany, user: user);
  const SessionRestoreResult.invalidated(String message)
    : this._(SessionRestoreVerdict.invalidated, message: message);
  const SessionRestoreResult.failed(String message)
    : this._(SessionRestoreVerdict.failed, message: message);
}

/// Restores a persisted Firebase session at startup (web refresh /
/// Android cold start) and re-validates everything the login flow would
/// have validated:
///
/// 1. the session actually survived (waited via `authStateChanges`, which
///    fires only after Firebase Auth initialization — including web
///    persistence restoration — has finished),
/// 2. the profile still exists and the account is still active,
/// 3. the device binding still points at THIS device (fresh server read,
///    never the local cache, never a silent re-bind).
///
/// Injectable seams keep every decision unit-testable without Firebase.
class SessionRestorer {
  /// Returns the restored Firebase auth uid, or null when signed out.
  final Future<String?> Function() readRestoredUid;

  /// Fresh profile read (server truth).
  final Future<UserModel> Function(String uid) readProfile;

  /// Firebase sign-out (invoked only on [SessionRestoreVerdict.invalidated]).
  final Future<void> Function() performSignOut;

  final DeviceIdentityProvider deviceIds;

  final Future<bool> Function() isConnected;

  /// Decides the company (and sets the scope). Required on purpose: no
  /// default may let a restored session in without a company.
  final Future<CompanyResolution> Function(UserModel user) resolveCompany;

  SessionRestorer({
    Future<String?> Function()? readRestoredUid,
    Future<UserModel> Function(String uid)? readProfile,
    Future<void> Function()? performSignOut,
    this.deviceIds = const DeviceIdentityProvider(),
    Future<bool> Function()? isConnected,
    required this.resolveCompany,
  }) : readRestoredUid = readRestoredUid ?? _defaultRestoredUid,
       readProfile = readProfile ?? _defaultReadProfile,
       performSignOut = performSignOut ?? _defaultSignOut,
       isConnected = isConnected ?? _defaultConnected;

  /// `authStateChanges().first` is the documented "wait for restoration"
  /// pattern: the stream fires its first event only after Firebase Auth
  /// has finished initializing (on web, after IndexedDB persistence
  /// restoration). A null event means no session survived.
  static Future<String?> _defaultRestoredUid() async {
    final user = await FirebaseAuth.instance.authStateChanges().first;
    return user?.uid;
  }

  static Future<UserModel> _defaultReadProfile(String uid) =>
      AuthService().getUser(uid);

  static Future<void> _defaultSignOut() => AuthService().signOut();

  static Future<bool> _defaultConnected() =>
      ConnectivityPlusProbe().hasUsableInterface();

  Future<SessionRestoreResult> restore() async {
    String? uid;
    try {
      uid = await readRestoredUid();
    } catch (_) {
      return const SessionRestoreResult.failed(
        SessionMessages.restoreCheckFailed,
      );
    }
    if (uid == null || uid.isEmpty) {
      return const SessionRestoreResult.signedOut();
    }

    bool online;
    try {
      online = await isConnected();
    } catch (_) {
      // Unknown connectivity: conservative offline handling (the login
      // screen's offline startup check owns restricted entry).
      online = false;
    }
    if (!online) return const SessionRestoreResult.restoredOffline();

    final UserModel profile;
    try {
      profile = await readProfile(uid);
    } on AppException {
      return const SessionRestoreResult.failed(
        SessionMessages.restoreCheckFailed,
      );
    } catch (_) {
      return const SessionRestoreResult.failed(
        SessionMessages.restoreCheckFailed,
      );
    }

    try {
      AuthService.ensureActive(profile);
    } on AppException catch (e) {
      // Reuse the exact login-time deactivation message: same account
      // state, same wording, wherever the gate fires.
      await _signOutQuietly();
      return SessionRestoreResult.invalidated(e.message);
    }

    final String deviceId;
    try {
      deviceId = (await deviceIds.current()).id;
    } on AppException {
      // Web browser storage failure (or unsupported platform): the
      // binding can never be validated this session. Fail closed to the
      // login form with the explicit storage message; the Firebase
      // session is kept so a transient storage problem is recoverable.
      return const SessionRestoreResult.failed(
        SessionMessages.restoreCheckFailed,
      );
    } catch (_) {
      return const SessionRestoreResult.failed(
        SessionMessages.restoreCheckFailed,
      );
    }

    final bound = profile.boundDeviceId;
    if (bound == null || bound.isEmpty) {
      // The binding was cleared (admin unbind) while this session
      // existed. NEVER re-claim silently: sign out; the explicit
      // re-login flow is the authorized recovery path.
      await _signOutQuietly();
      return const SessionRestoreResult.invalidated(
        SessionMessages.bindingReset,
      );
    }
    if (bound != deviceId) {
      await _signOutQuietly();
      return const SessionRestoreResult.invalidated(
        SessionMessages.bindingOtherDevice,
      );
    }
    final CompanyResolution company;
    try {
      company = await resolveCompany(profile);
    } catch (_) {
      await _signOutQuietly();
      return const SessionRestoreResult.failed(
        CompanySessionResolver.lookupFailedMessage,
      );
    }
    switch (company) {
      case CompanyReady():
        return SessionRestoreResult.restored(profile);
      case CompanyNeedsPicker():
        return SessionRestoreResult.needsCompany(profile);
      case CompanyUnlinked():
        await _signOutQuietly();
        return const SessionRestoreResult.invalidated(
          CompanySessionResolver.unlinkedMessage,
        );
    }
  }

  Future<void> _signOutQuietly() async {
    try {
      await performSignOut();
    } catch (_) {
      // Sign-out failures never block the verdict: the session that
      // remains cannot enter the shell (validation already failed).
    }
  }
}
