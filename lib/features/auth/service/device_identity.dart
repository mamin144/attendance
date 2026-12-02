import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/service/web_installation_identity.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';


/// Outcome of comparing the current device against a stored binding.
/// Pure decision (see [resolveBinding]) so it is unit-testable without
/// any platform or Firebase dependency.
enum BindingVerdict {
  /// No binding exists yet: the current device may claim it.
  bindFirst,

  /// Current device matches the stored binding: allow.
  allow,

  /// Stored binding belongs to another device: deny.
  deny,
}

/// Pure binding decision used by [AuthService.verifyOrBindDevice].
BindingVerdict resolveBinding({
  required String? boundDeviceId,
  required String currentDeviceId,
}) {
  if (boundDeviceId == null) return BindingVerdict.bindFirst;
  if (boundDeviceId == currentDeviceId) return BindingVerdict.allow;
  return BindingVerdict.deny;
}

/// Identifying information for the current device.
///
/// The identifier is platform-scoped (prefixed) so equal raw values on
/// different platforms can never collide. It is a preventive control,
/// NOT a cryptographic hardware identity: factory resets, OS behavior,
/// and rooted devices can change or spoof it (anomaly detection in
/// Phase 5 is the detective counterpart).
class DeviceIdentity {
  final String id;
  final String label;

  const DeviceIdentity({required this.id, required this.label});
}

/// Display labels for the identity flavors. Labels are descriptive text,
/// never identity data: no hostnames, user agents or hardware strings.
class InstallationIdLabel {
  static const web = 'Web browser (installation)';
}

/// Reads the current device identity.
///
/// - Web: browser installation identity created from secure random data and
///   persisted in origin storage (`WebInstallationIdentity`). NOT a hardware
///   identity — a cleared browser storage legitimately yields a new device
///   that goes through normal binding (and the existing
///   authorized-unbind/rebind procedure preserves switches between
///   platforms).
/// - Android: `AndroidDeviceInfo.id` (Settings.Secure.ANDROID_ID).
/// - iOS: `IosDeviceInfo.identifierForVendor` (nullable → unavailable).
/// - Anything else: explicit unsupported failure (fail-closed).
///
/// Never uses MAC addresses (unavailable to apps on modern OS versions).
/// `defaultTargetPlatform` (not dart:io) keeps this file web-safe.
/// The Web branch checks `kIsWeb` FIRST so a browser/PWA execution can
/// never reach native device-information plugins.
/// Tests subclass and override [current], or inject [webStore].
class DeviceIdentityProvider {
  const DeviceIdentityProvider({
    this.webStore = const SharedPrefsInstallationStore(),
  });

  /// Storage seam for the Web installation identity (tests inject fakes).
  final WebInstallationStore webStore;

  Future<DeviceIdentity> current() async {
    // Web must be checked before native plugins are constructed: browsers
    // have no hardware identity and every native plugin call would be an
    // unsupported platform-channel operation.
    if (kIsWeb) {
      // Single-flight: concurrent first-time callers (login flow, offline
      // startup check, sync engine) share ONE initialization, so a browser
      // session can never mint two competing installation ids. Failed
      // inits are not memoized (next caller retries).
      return WebInstallationIdentity.loadOrInitOnce(store: webStore);
    }
    final plugin = DeviceInfoPlugin();
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        final info = await plugin.androidInfo;
        final id = info.id;
        if (id.isEmpty) {
          throw AppException(
            message:
                'Could not read this device. Please contact your administrator.',
          );
        }
        final label = '${info.manufacturer} ${info.model}'.trim();
        return DeviceIdentity(
          id: 'android:$id',
          label: label.isEmpty ? 'Android device' : label,
        );
      case TargetPlatform.iOS:
        final info = await plugin.iosInfo;
        final vendorId = info.identifierForVendor;
        if (vendorId == null || vendorId.isEmpty) {
          throw AppException(
            message:
                'Could not read this device. Please contact your administrator.',
          );
        }
        final label = info.model.isEmpty ? 'iPhone' : info.model;
        return DeviceIdentity(id: 'ios:$vendorId', label: label);
      default:
        throw AppException(
          message:
              'Device binding is not supported on this platform. '
              'Please use the Android or iOS app, or contact your administrator.',
        );
    }
  }
}
