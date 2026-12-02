import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';

import '../fake_attendance_service.dart' show testSite;

/// Polygon-zone unit tests for the zone verdict pipeline
/// ([SiteService.resolveNearest] → [SiteMatch.rangeVerdict]) plus the
/// [SiteModel.validateZonePolygon] message mapping.
///
/// Circle-mode regression coverage stays in site_resolution_test.dart;
/// this file only adds polygon behavior and one explicit circle guard.
void main() {
  // ~56m × 56m square centered on the site pin, near Cairo.
  final square = const [
    LatLng(30.05045, 31.24860),
    LatLng(30.05045, 31.24920),
    LatLng(30.05095, 31.24920),
    LatLng(30.05095, 31.24860),
  ];

  SiteModel polygonSite({List<LatLng> polygon = const []}) => SiteModel(
        id: 'polygon-site',
        name: 'Polygon Site',
        latitude: 30.0507,
        longitude: 31.2489,
        radiusMeters: 100.0,
        isActive: true,
        createdBy: 'admin-uid',
        createdAt: DateTime(2026, 1, 1),
        zoneType: SiteModel.zoneTypePolygon,
        polygon: polygon,
      );

  SiteModel circleSite() => testSite();

  group('resolveNearest against a polygon zone', () {
    test('point inside the polygon reports zero boundary distance and inside',
        () {
      final match = SiteService.resolveNearest(
        latitude: 30.0507,
        longitude: 31.2489, // the pin, comfortably inside the square
        sites: [polygonSite(polygon: square)],
        accuracyMeters: 20,
      );

      expect(match.site.id, 'polygon-site');
      expect(match.isWithinRadius, isTrue);
      expect(match.rangeVerdict, SiteRangeVerdict.inside);
      expect(match.distanceMeters, 0.0);
    });

    test('point within the 5 m boundary tolerance counts inside (fail-open)',
        () {
      // ~3 m north of the top edge (edge latitude 30.05095): within the
      // documented boundary tolerance, the engine reports it on the
      // boundary (distance 0), which folds to inside.
      final match = SiteService.resolveNearest(
        latitude: 30.05095 + 3 / 111320,
        longitude: 31.2489,
        sites: [polygonSite(polygon: square)],
        accuracyMeters: 2,
      );

      expect(match.isWithinRadius, isTrue);
      expect(match.rangeVerdict, SiteRangeVerdict.inside);
      expect(match.distanceMeters, 0.0);
    });

    test(
        'precise fix clearly beyond the boundary is outside '
        '(accuracy gate satisfied)', () {
      // ~10 m north of the top edge with ±5 m accuracy: the near edge of
      // the error circle is still beyond the boundary.
      final match = SiteService.resolveNearest(
        latitude: 30.05095 + 10 / 111320,
        longitude: 31.2489,
        sites: [polygonSite(polygon: square)],
        accuracyMeters: 5,
      );

      expect(match.isWithinRadius, isFalse);
      expect(match.rangeVerdict, SiteRangeVerdict.outside);
      expect(match.distanceMeters, closeTo(10, 1));
    });

    test('coarse fix (accuracy > 50 m) beyond the boundary stays boundary',
        () {
      final match = SiteService.resolveNearest(
        latitude: 30.05095 + 10 / 111320,
        longitude: 31.2489,
        sites: [polygonSite(polygon: square)],
        accuracyMeters: 60,
      );

      expect(match.rangeVerdict, SiteRangeVerdict.boundary);
      expect(match.isWithinRadius, isFalse);
    });

    test('fix beyond the boundary with no accuracy reported is outside', () {
      final match = SiteService.resolveNearest(
        latitude: 30.05095 + 10 / 111320,
        longitude: 31.2489,
        sites: [polygonSite(polygon: square)],
      );

      expect(match.rangeVerdict, SiteRangeVerdict.outside);
    });

    test('straddling error circle is boundary, never a rejection', () {
      // 12 m beyond the boundary with ±15 m accuracy: the error circle
      // crosses the boundary, so the question cannot be closed either way.
      final match = SiteService.resolveNearest(
        latitude: 30.05095 + 12 / 111320,
        longitude: 31.2489,
        sites: [polygonSite(polygon: square)],
        accuracyMeters: 15,
      );

      expect(match.rangeVerdict, SiteRangeVerdict.boundary);
    });

    test(
        'invalid polygon (fewer than 3 vertices) falls back to circle '
        'verdict on radiusMeters', () {
      // Pin distance ~0 m but a useless ring: the site degrades to its
      // radius anchor instead of an always-outside polygon rule.
      final match = SiteService.resolveNearest(
        latitude: 30.0507,
        longitude: 31.2489,
        sites: [polygonSite(polygon: square.take(2).toList())],
        accuracyMeters: 5,
      );

      expect(match.isWithinRadius, isTrue);
      expect(match.distanceMeters, lessThan(5));
      // Proves the circle path was used: a polygon verdict would have
      // thrown/isNaN'd on an empty ring, and boundary distance would be 0.
      expect(match.site.isPolygonZone, isFalse);
    });

    test('circle zone verdict is unchanged by the polygon branch', () {
      // 30 m from a 100 m radius pin: inside, same as the legacy rule.
      final match = SiteService.resolveNearest(
        latitude: 30.0507 + 30 / 111320,
        longitude: 31.2489,
        sites: [circleSite()],
        accuracyMeters: 10,
      );

      expect(match.site.id, 'site-a');
      expect(match.isWithinRadius, isTrue);
      expect(match.rangeVerdict, SiteRangeVerdict.inside);
      expect(match.distanceMeters, closeTo(30, 2));
    });

    test('nearest-site SELECTION still uses pin distance, not boundary '
        'distance', () {
      // The position sits deep inside the polygon (boundary distance 0),
      // but only 5 m from a tiny circle site's pin. The deterministic
      // pin-distance rule selects the circle site, and the verdict is
      // then computed against that circle — not the polygon.
      final match = SiteService.resolveNearest(
        latitude: 30.0507,
        longitude: 31.24910 - 5 / (111320 * 0.866), // ~5 m west of the pin
        sites: [
          polygonSite(polygon: square), // contains the position
          testSite(id: 'circle-near', name: 'Circle Near',
              lat: 30.0507, lng: 31.24910, radius: 3),
        ],
      );

      expect(match.site.id, 'circle-near');
      expect(match.distanceMeters, closeTo(5, 1.5));
      expect(match.isWithinRadius, isFalse); // legacy no-accuracy rule
    });
  });

  group('SiteModel.validateZonePolygon messages', () {
    test('fewer than 3 points', () {
      expect(
        SiteModel.validateZonePolygon(const [LatLng(30, 31), LatLng(30, 31.1)]),
        'A polygon zone needs at least 3 points',
      );
      expect(
        SiteModel.validateZonePolygon(const []),
        'A polygon zone needs at least 3 points',
      );
    });

    test('invalid coordinate', () {
      expect(
        SiteModel.validateZonePolygon(const [
          LatLng(95, 31),
          LatLng(30, 31.1),
          LatLng(30.1, 31),
        ]),
        'A polygon point has invalid coordinates',
      );
    });

    test('duplicate consecutive vertex (also fires on a closed ring)', () {
      expect(
        SiteModel.validateZonePolygon(const [
          LatLng(30, 31),
          LatLng(30, 31),
          LatLng(30.1, 31),
          LatLng(30.1, 31.1),
        ]),
        'The polygon has two identical consecutive points',
      );
      // Explicitly closed rings (first == last) are the same issue.
      expect(
        SiteModel.validateZonePolygon(const [
          LatLng(30, 31),
          LatLng(30.1, 31),
          LatLng(30.1, 31.1),
          LatLng(30, 31),
        ]),
        'The polygon has two identical consecutive points',
      );
    });

    test('self intersection', () {
      // Bowtie: A-B then C-D cross.
      expect(
        SiteModel.validateZonePolygon(const [
          LatLng(30.00, 31.00),
          LatLng(30.10, 31.10),
          LatLng(30.10, 31.00),
          LatLng(30.00, 31.10),
        ]),
        contains('crosses itself'),
      );
    });

    test('zero area (collinear points)', () {
      expect(
        SiteModel.validateZonePolygon(const [
          LatLng(30.00, 31.00),
          LatLng(30.05, 31.00),
          LatLng(30.10, 31.00),
        ]),
        'The polygon has no area. Spread the points apart',
      );
    });

    test('valid ring returns null', () {
      final valid = const [
        LatLng(30.05045, 31.24860),
        LatLng(30.05045, 31.24920),
        LatLng(30.05095, 31.24920),
        LatLng(30.05095, 31.24860),
      ];
      expect(SiteModel.validateZonePolygon(valid), isNull);
      expect(PolygonGeometry.isValidPolygon(valid), isTrue);
    });
  });

  group('polygon exceptions (production message contract)', () {
    test('boundary exception quotes the zone boundary, keeps the assertable '
        'phrase', () {
      final ex = SiteBoundaryException.polygon(
        siteName: 'Polygon Site',
        distanceMeters: 12,
        accuracyMeters: 3,
      );

      expect(ex.message, contains('on the edge of the allowed range'));
      expect(ex.message, contains('Polygon Site'));
      expect(ex.message, contains('zone boundary'));
      expect(ex.radiusMeters, PolygonGeometry.boundaryToleranceMeters);
    });

    test('outside exception keeps the assertable phrase and site name', () {
      final ex = OutsideSiteRangeException.polygon(
        siteName: 'Polygon Site',
        distanceMeters: 40,
      );

      expect(ex.message, contains('outside the allowed range'));
      expect(ex.message, contains('Polygon Site'));
      expect(ex.message, contains('zone boundary'));
    });
  });
}
