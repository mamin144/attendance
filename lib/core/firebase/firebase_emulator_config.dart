import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Opt-in Firebase Emulator configuration for isolated manual testing.
///
/// Enabled only when explicitly passed as:
/// `--dart-define=USE_FIREBASE_EMULATOR=true`
///
/// Host can be overridden (e.g. physical device on same LAN) via:
/// `--dart-define=FIREBASE_EMULATOR_HOST=<ipv4>`
///
/// Default is `false` so production initialization behavior remains unchanged.
/// Emulator host/ports are used only when emulator mode is enabled.
const bool kUseFirebaseEmulator =
    bool.fromEnvironment('USE_FIREBASE_EMULATOR', defaultValue: false);

const String _kFirebaseEmulatorHostFromDefine =
    String.fromEnvironment('FIREBASE_EMULATOR_HOST', defaultValue: '127.0.0.1');

/// Emulator host for Auth/Firestore when emulator mode is explicitly enabled.
/// Default `127.0.0.1` suits USB + `adb reverse`; pass the computer LAN IPv4
/// for a physical device on the same network.
const String kFirebaseEmulatorHost = _kFirebaseEmulatorHostFromDefine;
const int kFirebaseAuthEmulatorPort = 9099;
const int kFirebaseFirestoreEmulatorPort = 8080;

@visibleForTesting
bool isFirebaseEmulatorEnabledFromDefine({String? rawValue}) {
  if (rawValue == null) return kUseFirebaseEmulator;
  return rawValue.toLowerCase() == 'true';
}

@visibleForTesting
String resolveFirebaseEmulatorHost({String? rawValue}) {
  if (rawValue == null) return _kFirebaseEmulatorHostFromDefine;
  final trimmed = rawValue.trim();
  return trimmed.isEmpty ? '127.0.0.1' : trimmed;
}

/// Configures the default Firebase app's Auth and Firestore to use local
/// emulators when [kUseFirebaseEmulator] is enabled.
///
/// Must be called after [Firebase.initializeApp] for the default app and
/// before the first use of [FirebaseAuth.instance] or
/// [FirebaseFirestore.instance].
Future<void> configureDefaultFirebaseEmulatorsIfEnabled() async {
  if (!kUseFirebaseEmulator) return;

  await FirebaseAuth.instance.useAuthEmulator(
    kFirebaseEmulatorHost,
    kFirebaseAuthEmulatorPort,
  );
  FirebaseFirestore.instance.useFirestoreEmulator(
    kFirebaseEmulatorHost,
    kFirebaseFirestoreEmulatorPort,
  );
}

/// Routes a secondary Firebase app's Auth instance to the Auth Emulator when
/// [kUseFirebaseEmulator] is enabled.
///
/// Safe to call multiple times for the same app; redundant configuration is
/// ignored so reused named apps (e.g. `userProvisioning`) stay isolated.
Future<void> configureFirebaseAuthEmulatorForAppIfEnabled(
  FirebaseApp app,
) async {
  if (!kUseFirebaseEmulator) return;

  try {
    await FirebaseAuth.instanceFor(app: app).useAuthEmulator(
      kFirebaseEmulatorHost,
      kFirebaseAuthEmulatorPort,
    );
  } on FirebaseAuthException {
    // Already configured for this app/instance in this process.
  } catch (_) {
    // Best-effort isolation guard; callers continue with explicit emulator mode.
  }
}
