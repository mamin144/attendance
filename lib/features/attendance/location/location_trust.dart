import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:geolocator/geolocator.dart';

/// Client-side trust verdict for one location fix (WP-01).
///
/// "Trusted" only means the platform's available mock-location signal was
/// supported and did not flag the fix. It is never physical proof that the
/// employee is on site, and it says nothing about rooted devices, runtime
/// hooks, or modified clients — those are outside this work package.
enum LocationTrustStatus {
  /// The platform exposes a supported mock-location signal, it did not flag
  /// this fix, and the fix is plausible. Accepted for attendance.
  trusted,

  /// The platform positively reported this fix as mocked/simulated.
  /// Always a hard rejection.
  mocked,

  /// No reliable mock-location signal is available on this platform (Web,
  /// iOS below 15, desktop). The fix cannot be called trusted, but an
  /// absent signal is not evidence of spoofing, so existing behavior
  /// continues. Accepted for attendance.
  signalUnavailable,

  /// The coordinates or accuracy are unusable. Not evidence of spoofing;
  /// the fix is discarded.
  invalid,
}

/// Immutable result of evaluating one [Position].
class LocationTrustDecision {
  const LocationTrustDecision._(this.status);

  final LocationTrustStatus status;

  static const LocationTrustDecision trusted = LocationTrustDecision._(
    LocationTrustStatus.trusted,
  );
  static const LocationTrustDecision mocked = LocationTrustDecision._(
    LocationTrustStatus.mocked,
  );
  static const LocationTrustDecision signalUnavailable =
      LocationTrustDecision._(LocationTrustStatus.signalUnavailable);
  static const LocationTrustDecision invalid = LocationTrustDecision._(
    LocationTrustStatus.invalid,
  );

  /// The fix passed a supported mock check.
  bool get isTrusted => status == LocationTrustStatus.trusted;

  /// The platform positively flagged the fix as mocked.
  bool get isPositivelyMocked => status == LocationTrustStatus.mocked;

  /// No reliable mock signal was available, so the fix is neither trusted
  /// nor rejected.
  bool get isSignalUnavailable =>
      status == LocationTrustStatus.signalUnavailable;

  /// Coordinates/accuracy are unusable.
  bool get isInvalid => status == LocationTrustStatus.invalid;

  /// The fix may be used for attendance (trusted or signal-unavailable).
  bool get isAccepted => isTrusted || isSignalUnavailable;
}

/// Thrown when the platform positively reports a mocked/simulated fix.
///
/// Deliberately distinct from a generic [AppException] so the cubit and the
/// offline capture can reject without writing anything and show the
/// localized recovery message.
class MockLocationDetectedException extends AppException {
  /// English message kept for logs and any non-localized fallback. The UI
  /// renders the localized copy instead.
  static const String defaultMessage =
      'A simulated location was detected. Attendance cannot be recorded '
      'while location simulation is active. Turn off any location '
      'simulation, then try again.';

  MockLocationDetectedException()
    : super(message: defaultMessage, code: 'mock-location');
}

/// One accepted fix plus the decision that accepted it.
class LocationFixSelection {
  const LocationFixSelection({required this.fix, required this.decision});

  final Position fix;
  final LocationTrustDecision decision;
}

/// Evaluates a fix against the client-side signals this app can actually
/// rely on.
///
/// Platform capability (see [platformProvidesMockSignal]):
/// - Android: `Position.isMocked` is wired to `Location.isMock()` (API 31+)
///   / `isFromMockProvider()` (API 18+), so both `true` and `false` are
///   meaningful.
/// - iOS: `isMocked` is only populated on iOS 15+ (from
///   `sourceInformation.isSimulatedBySoftware`). The deployment target is
///   13.0, so a `false` value cannot distinguish "real" from "old OS". A
///   `true` value is still a positive signal and still rejects; a `false`
///   value is [LocationTrustStatus.signalUnavailable], never trusted.
/// - Web: `geolocator_web` hardcodes `isMocked: false`, which is not
///   evidence of anything. Classified [LocationTrustStatus.signalUnavailable]
///   so current PWA attendance behavior is preserved.
class LocationTrustEvaluator {
  const LocationTrustEvaluator({this.mockSignalAvailable});

  /// Overrides platform capability detection. Null derives it from the
  /// running platform. Tests inject this to stay deterministic.
  final bool? mockSignalAvailable;

  /// Whether the current platform exposes a reliable mock-location signal.
  static bool platformProvidesMockSignal() {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android;
  }

  /// Evaluate one fix in a fixed order: positive mock flag, invalid data,
  /// unsupported signal, trusted.
  LocationTrustDecision evaluate(Position position) {
    // A positive flag is meaningful even on platforms where `false` is not
    // (iOS 15+), so it is checked before capability.
    if (position.isMocked) return LocationTrustDecision.mocked;
    if (!_isPlausibleFix(position)) return LocationTrustDecision.invalid;
    if (!(mockSignalAvailable ?? platformProvidesMockSignal())) {
      return LocationTrustDecision.signalUnavailable;
    }
    return LocationTrustDecision.trusted;
  }

  static bool _isPlausibleFix(Position position) {
    final lat = position.latitude;
    final lng = position.longitude;
    final accuracy = position.accuracy;
    if (!lat.isFinite || lat < -90 || lat > 90) return false;
    if (!lng.isFinite || lng < -180 || lng > 180) return false;
    if (!accuracy.isFinite || accuracy < 0) return false;
    return true;
  }
}

/// Selects the usable fix from a batch of readings.
///
/// Policy (deterministic, conservative):
/// 1. Any positively mocked reading rejects the whole batch — a better
///    accuracy on a mocked fix can never win.
/// 2. Invalid readings are discarded.
/// 3. The most accurate accepted reading (trusted or signal-unavailable)
///    is returned; null when none is usable.
///
/// Throws [MockLocationDetectedException] on policy 1.
LocationFixSelection? selectBestAcceptedFix(
  Iterable<Position> readings, {
  LocationTrustEvaluator evaluator = const LocationTrustEvaluator(),
}) {
  LocationFixSelection? best;
  for (final fix in readings) {
    final decision = evaluator.evaluate(fix);
    if (decision.isPositivelyMocked) {
      throw MockLocationDetectedException();
    }
    if (!decision.isAccepted) continue;
    if (best == null || fix.accuracy < best.fix.accuracy) {
      best = LocationFixSelection(fix: fix, decision: decision);
    }
  }
  return best;
}
