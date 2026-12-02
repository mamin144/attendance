import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/location/location_trust.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/l10n/app_localizations_ar.dart';
import 'package:attendance/l10n/app_localizations_en.dart';

/// WP-01 unit tests for the centralized location trust decision.
///
/// Deterministic: no GPS, no platform channels. Platform capability is
/// injected through [LocationTrustEvaluator.mockSignalAvailable].
void main() {
  // Android-like platform: `Position.isMocked` is meaningful in both
  // directions.
  const android = LocationTrustEvaluator(mockSignalAvailable: true);
  // Web / iOS<15 / desktop: `isMocked` carries no reliable signal.
  const unsupported = LocationTrustEvaluator(mockSignalAvailable: false);

  group('evaluate', () {
    test('genuine Android fix is trusted', () {
      final fix = MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 10);
      final decision = android.evaluate(fix);

      expect(decision.status, LocationTrustStatus.trusted);
      expect(decision.isTrusted, isTrue);
      expect(decision.isAccepted, isTrue);
      expect(decision.isPositivelyMocked, isFalse);
    });

    test('positively mocked fix is always mocked', () {
      final fix = MockGeolocator.positionAt(
        30.0507,
        31.2489,
        accuracy: 10,
        isMocked: true,
      );
      final decision = android.evaluate(fix);

      expect(decision.status, LocationTrustStatus.mocked);
      expect(decision.isPositivelyMocked, isTrue);
      expect(decision.isAccepted, isFalse);
      expect(decision.isTrusted, isFalse);
    });

    test('positive mock flag rejects even where false is not meaningful', () {
      // iOS 15+ / Web could still report a positive flag; a positive flag
      // is evidence, an absent signal is not.
      final fix = MockGeolocator.positionAt(
        30.0507,
        31.2489,
        isMocked: true,
      );
      final decision = unsupported.evaluate(fix);

      expect(decision.status, LocationTrustStatus.mocked);
      expect(decision.isPositivelyMocked, isTrue);
    });

    test('invalid coordinates are invalid, not spoofing evidence', () {
      final fix = MockGeolocator.positionAt(999, 999, accuracy: -5);
      final decision = android.evaluate(fix);

      expect(decision.status, LocationTrustStatus.invalid);
      expect(decision.isInvalid, isTrue);
      expect(decision.isPositivelyMocked, isFalse);
      expect(decision.isAccepted, isFalse);
    });

    test('NaN accuracy is invalid', () {
      final fix = MockGeolocator.positionAt(
        30.0507,
        31.2489,
        accuracy: double.nan,
      );
      expect(android.evaluate(fix).status, LocationTrustStatus.invalid);
    });

    test('unsupported signal is unavailable, never trusted', () {
      final fix = MockGeolocator.positionAt(30.0507, 31.2489);
      final decision = unsupported.evaluate(fix);

      expect(decision.status, LocationTrustStatus.signalUnavailable);
      expect(decision.isSignalUnavailable, isTrue);
      expect(decision.isTrusted, isFalse);
      // Absence of a signal is not proof of spoofing: behavior continues.
      expect(decision.isAccepted, isTrue);
    });
  });

  group('batch selection policy', () {
    test('genuine fix is selected unchanged', () {
      final fix = MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 10);
      final selection = selectBestAcceptedFix([fix], evaluator: android);

      expect(selection, isNotNull);
      expect(selection!.fix, same(fix));
      expect(selection.decision.isTrusted, isTrue);
    });

    test('any mocked reading rejects the whole batch', () {
      final genuine = MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 8);
      final mocked = MockGeolocator.positionAt(
        30.0507,
        31.2489,
        accuracy: 3,
        isMocked: true,
      );

      expect(
        () => selectBestAcceptedFix([genuine, mocked], evaluator: android),
        throwsA(isA<MockLocationDetectedException>()),
      );
    });

    test('a better-accuracy mocked fix is never selected', () {
      final mocked = MockGeolocator.positionAt(
        30.0507,
        31.2489,
        accuracy: 1, // far better on paper
        isMocked: true,
      );
      final genuine = MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 40);

      expect(
        () => selectBestAcceptedFix([mocked, genuine], evaluator: android),
        throwsA(isA<MockLocationDetectedException>()),
      );
    });

    test('invalid readings are discarded; best accepted wins', () {
      final invalid = MockGeolocator.positionAt(999, 999, accuracy: 1);
      final coarse = MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 40);
      final precise = MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 6);

      final selection = selectBestAcceptedFix(
        [invalid, coarse, precise],
        evaluator: android,
      );

      expect(selection, isNotNull);
      expect(selection!.fix, same(precise));
    });

    test('unsupported-platform readings stay accepted (no signal != proof)', () {
      final a = MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 30);
      final b = MockGeolocator.positionAt(30.0508, 31.2490, accuracy: 12);

      final selection = selectBestAcceptedFix([a, b], evaluator: unsupported);

      expect(selection, isNotNull);
      expect(selection!.fix, same(b));
      expect(selection.decision.isSignalUnavailable, isTrue);
    });

    test('null when every reading is invalid', () {
      final a = MockGeolocator.positionAt(999, 999, accuracy: 5);
      final b = MockGeolocator.positionAt(30.0507, 31.2489, accuracy: -1);

      expect(
        selectBestAcceptedFix([a, b], evaluator: android),
        isNull,
      );
    });
  });

  group('localized user message', () {
    test('English copy is clear and non-accusatory', () {
      final l = AppLocalizationsEn();

      expect(l.attendanceMockLocationTitle, isNotEmpty);
      expect(l.attendanceMockLocationTitle.toLowerCase(), contains('location'));
      expect(
        l.attendanceMockLocationMessage.toLowerCase(),
        contains('simulated location'),
      );
      // Safe recovery action is present, no bypass instructions.
      expect(
        l.attendanceMockLocationMessage.toLowerCase(),
        contains('turn off'),
      );
    });

    test('Arabic copy exists and is distinct from English', () {
      final ar = AppLocalizationsAr();
      final en = AppLocalizationsEn();

      expect(ar.attendanceMockLocationTitle, isNotEmpty);
      expect(ar.attendanceMockLocationMessage, isNotEmpty);
      expect(ar.attendanceMockLocationTitle, isNot(en.attendanceMockLocationTitle));
      expect(ar.attendanceMockLocationMessage, isNot(en.attendanceMockLocationMessage));
    });
  });
}
