// Debug Location Probe — pure geometry/label tests.
//
// These check only the local maths that turns a fix into a single distance
// number. Nothing here reaches a platform channel or the attendance path.
//
// Run only this file:
//   flutter test test/dev_tools/location_probe/probe_geometry_test.dart

import 'package:attendance/features/dev_tools/location_probe/model/probe_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('distanceMeters', () {
    test('one degree of latitude is about 111.2 km', () {
      final distance = distanceMeters(
        fromLatitude: 30.0,
        fromLongitude: 31.0,
        toLatitude: 31.0,
        toLongitude: 31.0,
      );
      // Haversine on the mean radius; 111.19 km per degree at this scale.
      expect(distance, closeTo(111195, 50));
    });

    test('a small offset is measured in metres, not degrees', () {
      // ~0.00009 degrees of latitude ≈ 10 m.
      final distance = distanceMeters(
        fromLatitude: 30.0,
        fromLongitude: 31.0,
        toLatitude: 30.00009,
        toLongitude: 31.0,
      );
      expect(distance, closeTo(10, 0.5));
    });

    test('the same point is zero metres', () {
      final distance = distanceMeters(
        fromLatitude: 30.123456,
        fromLongitude: 31.654321,
        toLatitude: 30.123456,
        toLongitude: 31.654321,
      );
      expect(distance, 0);
    });

    test('swapping the points gives the same distance', () {
      final forward = distanceMeters(
        fromLatitude: 30.0,
        fromLongitude: 31.0,
        toLatitude: 30.01,
        toLongitude: 31.02,
      );
      final backward = distanceMeters(
        fromLatitude: 30.01,
        fromLongitude: 31.02,
        toLatitude: 30.0,
        toLongitude: 31.0,
      );
      expect(forward, closeTo(backward, 1e-6));
    });

    test('a longitude offset shrinks with latitude', () {
      double atLatitude(double latitude) => distanceMeters(
        fromLatitude: latitude,
        fromLongitude: 31.0,
        toLatitude: latitude,
        toLongitude: 31.001,
      );

      expect(atLatitude(0), greaterThan(atLatitude(60)));
      // cos(60°) = 0.5, so the equator distance is about twice the 60° one.
      expect(atLatitude(0) / atLatitude(60), closeTo(2, 0.02));
    });
  });

  group('browserLabel', () {
    test('extracts the Chrome version', () {
      expect(
        browserLabel(
          browserName: 'chrome',
          userAgent:
              'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/156.0.0.0 Mobile Safari/537.36',
        ),
        'chrome 156.0',
      );
    });

    test('extracts the Edge version', () {
      expect(
        browserLabel(
          browserName: 'edge',
          userAgent:
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/156.0.0.0 Safari/537.36 '
              'Edg/156.0.0.0',
        ),
        'edge 156.0',
      );
    });

    test('a recognisable browser without a version token is not invented', () {
      expect(
        browserLabel(browserName: 'chrome', userAgent: 'something else'),
        'chrome',
      );
    });
  });
}
