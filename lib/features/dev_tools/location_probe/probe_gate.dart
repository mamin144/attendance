import 'package:flutter/foundation.dart';

/// Compile-time gate for the debug-only Location Probe.
///
/// The probe exists to measure what the platform actually reports (accuracy,
/// fix age, time-to-fix, outcome) on real devices. It is a measuring
/// instrument, not a product surface:
///
/// - it lives behind [enabled], which is a **compile-time constant**;
/// - in a release build `kReleaseMode` is `true`, so [enabled] is `false` and
///   every `if (LocationProbeGate.enabled)` branch is removed by the compiler
///   together with its entry point;
/// - it can also be switched off in a debug build with
///   `--dart-define=ATT_LOCATION_PROBE=false`;
/// - it is only reachable in a debug build through the explicit boot switch
///   `--dart-define=ATT_PROBE_BOOT=true`, so a normal debug build shows no
///   probe surface at all and the probe needs no employee account.
///
/// It must never be imported by an attendance, offline, or sync code path.
abstract final class LocationProbeGate {
  /// `--dart-define=ATT_LOCATION_PROBE=false` disables the probe even in a
  /// debug build. Defaults to on, because the default build type is debug.
  static const bool _envEnabled = bool.fromEnvironment(
    'ATT_LOCATION_PROBE',
    defaultValue: true,
  );

  /// True only outside a release build, and only when not explicitly
  /// disabled. Constant-folded at compile time.
  static const bool enabled = !kReleaseMode && _envEnabled;

  /// Opens the app straight on the probe, without any sign-in.
  ///
  /// The probe must not require an employee account, and the only debug entry
  /// is this explicit boot switch: a normal debug build shows no probe
  /// surface anywhere. Also constant-false in release, so a release binary
  /// built with the same `--dart-define` still cannot reach it.
  static const bool bootDirectly =
      enabled && bool.fromEnvironment('ATT_PROBE_BOOT', defaultValue: false);

  /// Pure form of [enabled], so both halves can be exercised by a test
  /// instead of asserted rhetorically.
  @visibleForTesting
  static bool isEnabled({
    required bool releaseMode,
    required bool envEnabled,
  }) => !releaseMode && envEnabled;
}
