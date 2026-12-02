import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';

import 'fake_attendance_service.dart' show testSite;

/// Phase 2 unit tests: nearest-site resolution (pure, no Firebase).
///
/// Uses the REAL production resolver [SiteService.resolveNearest].
void main() {
  group('SiteService.resolveNearest', () {
    test('nearest active site wins', () {
      final sites = [
        testSite(id: 'far', name: 'Far', lat: 30.0507, lng: 31.2489),
        testSite(id: 'near', name: 'Near', lat: 30.0510, lng: 31.2490),
      ];

      final match = SiteService.resolveNearest(
        latitude: 30.0510,
        longitude: 31.2490,
        sites: sites,
      );

      expect(match, isA<SiteMatch>());
      expect(match.site.id, 'near');
      expect(match.isWithinRadius, isTrue);
      expect(match.distanceMeters, lessThan(5));
    });

    test('overlapping sites: nearest wins even when both in range', () {
      final sites = [
        testSite(id: 'a', name: 'A', lat: 30.0000, lng: 31.0000, radius: 500),
        testSite(id: 'b', name: 'B', lat: 30.0005, lng: 31.0000, radius: 500),
      ];

      // ~55m north of A, ~0m from B.
      final match = SiteService.resolveNearest(
        latitude: 30.0005,
        longitude: 31.0000,
        sites: sites,
      );

      expect(match.site.id, 'b');
      expect(match.isWithinRadius, isTrue);
    });

    test('out of range resolves nearest with isWithinRadius false', () {
      final sites = [testSite(radius: 100)];

      final match = SiteService.resolveNearest(
        latitude: 30.0507 + 0.005, // ~500m away
        longitude: 31.2489 + 0.005,
        sites: sites,
      );

      expect(match.site.id, 'site-a');
      expect(match.isWithinRadius, isFalse);
      expect(match.distanceMeters, greaterThan(100));
    });

    test('inactive sites are never valid', () {
      final sites = [testSite(id: 'off', name: 'Off', isActive: false)];

      expect(
        () => SiteService.resolveNearest(
          latitude: 30.0507,
          longitude: 31.2489,
          sites: sites,
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('inactive near site is skipped for a farther active one', () {
      final sites = [
        testSite(
          id: 'off',
          name: 'Off',
          lat: 30.0510,
          lng: 31.2490,
          isActive: false,
        ),
        testSite(id: 'on', name: 'On', lat: 30.0507, lng: 31.2489),
      ];

      final match = SiteService.resolveNearest(
        latitude: 30.0510,
        longitude: 31.2490,
        sites: sites,
      );

      expect(match.site.id, 'on');
    });

    test('each site uses its own radius', () {
      final sites = [testSite(id: 'small', name: 'Small', radius: 10)];

      // ~55m away: inside a 100m radius but outside a 10m one.
      final match = SiteService.resolveNearest(
        latitude: 30.0507 + 0.0005,
        longitude: 31.2489,
        sites: sites,
      );

      expect(match.isWithinRadius, isFalse);

      final wide = [testSite(id: 'wide', name: 'Wide', radius: 500)];
      final matchWide = SiteService.resolveNearest(
        latitude: 30.0507 + 0.0005,
        longitude: 31.2489,
        sites: wide,
      );
      expect(matchWide.isWithinRadius, isTrue);
    });

    test('empty site list throws NoActiveSitesException', () {
      expect(
        () => SiteService.resolveNearest(
          latitude: 30.0,
          longitude: 31.0,
          sites: const [],
        ),
        throwsA(isA<NoActiveSitesException>()),
      );
    });

    test('tie resolves to the first site (deterministic)', () {
      final sites = [
        testSite(id: 'first', name: 'First'),
        testSite(id: 'second', name: 'Second'),
      ];

      final match = SiteService.resolveNearest(
        latitude: 30.0507,
        longitude: 31.2489,
        sites: sites,
      );

      expect(match.site.id, 'first');
      expect(match.distanceMeters, 0);
    });
  });
}
