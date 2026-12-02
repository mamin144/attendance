import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';

/// Phase 1 unit tests: SiteModel serialization, defaults, validation.
/// Pure-Dart tests (Timestamp construction needs no Firebase app).

SiteModel testSite() => SiteModel(
  id: 'site-1',
  name: 'Head office',
  latitude: 30.0507,
  longitude: 31.2489,
  radiusMeters: 100.0,
  isActive: true,
  createdBy: 'admin-uid',
  createdAt: DateTime(2026, 1, 1, 9),
);

void main() {
  group('SiteModel serialization', () {
    test('toFirestore contains all required fields', () {
      final map = testSite().toFirestore();

      expect(map['name'], 'Head office');
      expect(map['latitude'], 30.0507);
      expect(map['longitude'], 31.2489);
      expect(map['radiusMeters'], 100.0);
      expect(map['isActive'], isTrue);
      expect(map['createdBy'], 'admin-uid');
      expect(map['createdAt'], isA<Timestamp>());
    });

    test('missing optional fields fall back to safe defaults', () {
      // Simulates an old/partial document: only name + coordinates.
      final site = SiteModel(
        id: 'x',
        name: ' partial ',
        latitude: 0,
        longitude: 0,
        createdBy: '',
        createdAt: DateTime.now(),
      );

      expect(site.radiusMeters, SiteModel.defaultRadiusMeters);
      expect(site.isActive, isTrue);
    });

    test('default radius is 100m', () {
      expect(SiteModel.defaultRadiusMeters, 100.0);
    });

    test('copyWith updates only given fields', () {
      final updated = testSite().copyWith(isActive: false, name: 'Branch');

      expect(updated.isActive, isFalse);
      expect(updated.name, 'Branch');
      expect(updated.latitude, 30.0507);
    });

    test('equality is value-based', () {
      expect(testSite(), testSite());
      expect(testSite(), isNot(testSite().copyWith(name: 'Other')));
    });
  });

  group('SiteModel form validation', () {
    test('name required', () {
      expect(SiteModel.validateName(null), isNotNull);
      expect(SiteModel.validateName('   '), isNotNull);
      expect(SiteModel.validateName('HQ'), isNull);
    });

    test('latitude range', () {
      expect(SiteModel.validateLatitudeText(null), isNotNull);
      expect(SiteModel.validateLatitudeText('abc'), isNotNull);
      expect(SiteModel.validateLatitudeText('-91'), isNotNull);
      expect(SiteModel.validateLatitudeText('91'), isNotNull);
      expect(SiteModel.validateLatitudeText('-90'), isNull);
      expect(SiteModel.validateLatitudeText('90'), isNull);
      expect(SiteModel.validateLatitudeText('30.0507'), isNull);
    });

    test('longitude range', () {
      expect(SiteModel.validateLongitudeText(null), isNotNull);
      expect(SiteModel.validateLongitudeText('abc'), isNotNull);
      expect(SiteModel.validateLongitudeText('-181'), isNotNull);
      expect(SiteModel.validateLongitudeText('181'), isNotNull);
      expect(SiteModel.validateLongitudeText('-180'), isNull);
      expect(SiteModel.validateLongitudeText('180'), isNull);
      expect(SiteModel.validateLongitudeText('31.2489'), isNull);
    });

    test('radius: empty means default, otherwise must be > 0', () {
      expect(SiteModel.validateRadiusText(null), isNull);
      expect(SiteModel.validateRadiusText(''), isNull);
      expect(SiteModel.validateRadiusText('0'), isNotNull);
      expect(SiteModel.validateRadiusText('-5'), isNotNull);
      expect(SiteModel.validateRadiusText('abc'), isNotNull);
      expect(SiteModel.validateRadiusText('150'), isNull);
    });
  });

  group('SiteModel.validateSite (service-level)', () {
    test('accepts valid values', () {
      expect(
        SiteModel.validateSite(
          name: 'HQ',
          latitude: 30.0,
          longitude: 31.0,
          radiusMeters: 100,
        ),
        isNull,
      );
    });

    test('rejects empty name', () {
      expect(
        SiteModel.validateSite(
          name: '  ',
          latitude: 30.0,
          longitude: 31.0,
          radiusMeters: 100,
        ),
        isNotNull,
      );
    });

    test('rejects out-of-range coordinates', () {
      expect(
        SiteModel.validateSite(
          name: 'HQ',
          latitude: 95.0,
          longitude: 31.0,
          radiusMeters: 100,
        ),
        isNotNull,
      );
      expect(
        SiteModel.validateSite(
          name: 'HQ',
          latitude: 30.0,
          longitude: 200.0,
          radiusMeters: 100,
        ),
        isNotNull,
      );
    });

    test('rejects non-positive radius', () {
      expect(
        SiteModel.validateSite(
          name: 'HQ',
          latitude: 30.0,
          longitude: 31.0,
          radiusMeters: 0,
        ),
        isNotNull,
      );
    });
  });
}
