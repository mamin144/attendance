import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device identity for Web browsers (Phase 2).
///
/// A browser cannot provide hardware-backed device information, so an
/// installation identity is generated ONCE per browser profile from
/// cryptographically secure random data ([Random.secure]) and persisted in
/// the browser origin storage (`localStorage` through `shared_preferences`).
///
/// SECURITY BOUNDARY (must never be claimed otherwise):
/// - This is a BROWSER INSTALLATION identity, not a hardware identity.
/// - A user clearing browser storage (site data) legitimately produces a new
///   identity; the app then treats it as a new device going through the
///   normal binding flow (existing login/binding checks still run).
/// - Browser storage can also be cleared by policy or evicted; nothing in
///   Web guarantees permanently durable storage.
/// - It is NOT derived from fingerprints, user agents, hostnames, IPs or
///   MAC addresses, and it is NOT a shared value across users of the same
///   browser.
/// - Enforcement never changed: `AuthService.verifyOrBindDevice` still
///   compares against the stored `boundDeviceId` exactly as on Android/iOS,
///   so a user bound to their Android device receives the existing
///   "linked to another device" failure on Web until an administrator
///   performs the existing authorized unbind/rebind procedure.
///
/// Keys format: `web:` + 64 lowercase hex chars (32 random bytes), so an
/// installation id can never collide with an `android:`/`ios:` id.
abstract class WebInstallationStore {
  /// Reads the persisted installation id, or null when absent.
  Future<String?> read();

  /// Persists the installation id. Throws on storage failure.
  Future<void> write(String value);
}

/// Default store backed by `shared_preferences` (localStorage on Web).
class SharedPrefsInstallationStore implements WebInstallationStore {
  const SharedPrefsInstallationStore();

  @override
  Future<String?> read() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(WebInstallationIdentity.storageKey);
  }

  @override
  Future<void> write(String value) async {
    final prefs = await SharedPreferences.getInstance();
    final ok = await prefs.setString(WebInstallationIdentity.storageKey, value);
    if (ok == false) {
      throw AppException(
        message: WebInstallationIdentity._storageFailureMessage,
      );
    }
  }
}

/// Loads or initializes the browser installation identity.
class WebInstallationIdentity {
  WebInstallationIdentity._();

  /// Storage key. Versioned: never read older keys as identity.
  static const storageKey = 'attendance.web.device.installationId.v1';

  /// Error surfaced when the browser refuses or fails storage access.
  /// Fail-closed: an identity that cannot be PERSISTED and READ BACK is
  /// never used, so a refresh can never silently mint a second device.
  static const _storageFailureMessage =
      'Browser storage is not available in this context. '
      'Please open the app in a normal browser window '
      '(not private/incognito if restricted) and try again, '
      'or contact your administrator.';

  /// Loads the persisted id, or generates and persists a fresh one.
  ///
  /// - [store] defaults to [SharedPrefsInstallationStore]; tests inject.
  /// - [random] defaults to `Random.secure()`; tests inject deterministic.
  /// - Corrupted values (wrong prefix/length/characters) are treated as
  ///   absent: a fresh identity is generated and persisted, which is the
  ///   same path a genuinely cleared storage takes.
  static Future<DeviceIdentity> loadOrInit({
    WebInstallationStore store = const SharedPrefsInstallationStore(),
    Random? random,
  }) async {
    String? persisted;
    try {
      persisted = await store.read();
    } on AppException {
      rethrow;
    } catch (_) {
      // Storage read failure (unavailable, quota, plugin error): explicit
      // failure, never a throwaway identity.
      throw AppException(message: _storageFailureMessage);
    }

    final valid = persisted != null && isWellFormed(persisted);
    if (valid) {
      return DeviceIdentity(id: persisted, label: InstallationIdLabel.web);
    }

    // Absent or corrupted: generate once, persist BEFORE using it.
    final id = generate(random: random ?? Random.secure());
    try {
      await store.write(id);
    } on AppException {
      rethrow;
    } catch (_) {
      throw AppException(message: _storageFailureMessage);
    }
    return DeviceIdentity(id: id, label: InstallationIdLabel.web);
  }

  /// Process-wide single-flight guard for [loadOrInitOnce]. At most one
  /// generation/initialization runs per browser session: concurrent
  /// callers (login, offline startup check, sync engine) share the same
  /// future, so two competing installation ids can never be minted in
  /// one session even on the very first cold start.
  static Completer<DeviceIdentity>? _onceInit;

  /// Test-only reset for the once-guard (each test starts clean).
  @visibleForTesting
  static void resetOnceInit() => _onceInit = null;

  /// [loadOrInit] with process-wide single-flight semantics.
  ///
  /// - Concurrent first-time callers share ONE initialization and get the
  ///   SAME identity (fixes the first-binding race where two callers each
  ///   generated a different id before either persisted).
  /// - A FAILED initialization is deliberately not memoized: the storage
  ///   problem may be transient, so the next caller retries from scratch.
  ///   Single-flight applies to the success path only.
  static Future<DeviceIdentity> loadOrInitOnce({
    WebInstallationStore store = const SharedPrefsInstallationStore(),
    Random? random,
  }) {
    final inFlight = _onceInit;
    if (inFlight != null) return inFlight.future;
    final completer = Completer<DeviceIdentity>();
    _onceInit = completer;
    loadOrInit(store: store, random: random).then(
      (identity) {
        completer.complete(identity);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_onceInit, completer)) _onceInit = null;
        completer.completeError(error, stackTrace);
      },
    );
    return completer.future;
  }

  /// Generates `web:` + 40 lowercase hex chars (20 random bytes via
  /// [Random.secure]) — 160 bits of entropy, URL-free and fingerprint-free.
  static String generate({required Random random}) {
    final bytes = List<int>.generate(20, (_) => random.nextInt(256));
    final buffer = StringBuffer('web:');
    for (final b in bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Accepts only exactly the shape this class generates.
  static bool isWellFormed(String value) =>
      value.length == 44 &&
      value.startsWith('web:') &&
      _hex(value.substring(4));

  static bool _hex(String s) {
    for (final c in s.codeUnits) {
      final isDigit = c >= 0x30 && c <= 0x39;
      final isLowerHex = c >= 0x61 && c <= 0x66;
      if (!isDigit && !isLowerHex) return false;
    }
    return true;
  }
}
