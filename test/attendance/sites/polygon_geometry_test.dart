import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';

/// Geometric helpers shared by the tests below.
///
/// All fixtures use degree-sized coordinates small enough that the engine's
/// planar approximations are accurate to well under a metre, so approximate
/// assertions can stay tight where the spec allows and loose where rounding
/// actually matters (areas, spherical sums).
void main() {
  group('isValidCoordinate', () {
    test('accepts ordinary coordinates', () {
      expect(PolygonGeometry.isValidCoordinate(30.0, 31.0), isTrue);
      expect(PolygonGeometry.isValidCoordinate(-90.0, -180.0), isTrue);
      expect(PolygonGeometry.isValidCoordinate(90.0, 180.0), isTrue);
    });

    test('rejects out-of-range and non-finite coordinates', () {
      expect(PolygonGeometry.isValidCoordinate(95.0, 0.0), isFalse);
      expect(PolygonGeometry.isValidCoordinate(-95.0, 0.0), isFalse);
      expect(PolygonGeometry.isValidCoordinate(0.0, 200.0), isFalse);
      expect(PolygonGeometry.isValidCoordinate(0.0, -200.0), isFalse);
      expect(PolygonGeometry.isValidCoordinate(double.nan, 0.0), isFalse);
      expect(PolygonGeometry.isValidCoordinate(0.0, double.infinity), isFalse);
    });
  });

  group('validate', () {
    test('accepts a simple convex square with no issues', () {
      final square = [
        const LatLng(30.0, 31.0),
        const LatLng(30.0009, 31.0),
        const LatLng(30.0009, 31.00105),
        const LatLng(30.0, 31.00105),
      ];
      expect(PolygonGeometry.validate(square), isEmpty);
      expect(PolygonGeometry.isValidPolygon(square), isTrue);
    });

    test('reports selfIntersection for a bow-tie polygon', () {
      final bowTie = [
        const LatLng(0.0, 0.0),
        const LatLng(0.0, 0.01),
        const LatLng(0.01, 0.0),
        const LatLng(0.01, 0.01),
      ];
      final issues = PolygonGeometry.validate(bowTie);
      expect(
        issues.any((i) => i.issue == PolygonIssue.selfIntersection),
        isTrue,
        reason: 'bow-tie must be flagged as self-intersecting',
      );
      expect(PolygonGeometry.isValidPolygon(bowTie), isFalse);
    });

    test('reports duplicateConsecutiveVertex with the later vertex index', () {
      final duplicated = [
        const LatLng(0.0, 0.0),
        const LatLng(0.0, 0.0), // duplicate of index 0
        const LatLng(0.01, 0.0),
        const LatLng(0.0, 0.01),
      ];
      final issues = PolygonGeometry.validate(duplicated);
      final duplicates = issues
          .where((i) => i.issue == PolygonIssue.duplicateConsecutiveVertex)
          .toList();
      expect(duplicates, isNotEmpty);
      expect(
        duplicates.any((i) => i.vertexIndex == 1),
        isTrue,
        reason: 'the repeated vertex itself is the offending one',
      );
      expect(PolygonGeometry.isValidPolygon(duplicated), isFalse);
    });

    test('treats a closed ring (first == last) as a duplicate pair', () {
      final closedRing = [
        const LatLng(0.0, 0.0),
        const LatLng(0.01, 0.0),
        const LatLng(0.0, 0.01),
        const LatLng(0.0, 0.0),
      ];
      final issues = PolygonGeometry.validate(closedRing);
      expect(
        issues.any((i) => i.issue == PolygonIssue.duplicateConsecutiveVertex),
        isTrue,
        reason: 'callers must pass open rings; first == last is degenerate',
      );
    });

    test('reports invalidCoordinate with the first offending index', () {
      final bad = [
        const LatLng(95.0, 0.0), // latitude out of range
        const LatLng(0.0, 200.0), // longitude out of range
        const LatLng(0.0, 0.0),
      ];
      final issues = PolygonGeometry.validate(bad);
      final invalid = issues
          .where((i) => i.issue == PolygonIssue.invalidCoordinate)
          .toList();
      expect(invalid.length, 2);
      expect(invalid.first.vertexIndex, 0);
    });

    test('reports invalidCoordinate for NaN vertices', () {
      final nanVertices = [
        const LatLng(double.nan, 0.0),
        const LatLng(0.0, 0.01),
        const LatLng(0.01, 0.0),
      ];
      final issues = PolygonGeometry.validate(nanVertices);
      expect(
        issues.any((i) => i.issue == PolygonIssue.invalidCoordinate),
        isTrue,
      );
    });

    test('reports zeroArea for collinear vertices', () {
      final collinear = [
        const LatLng(0.0, 0.0),
        const LatLng(0.0, 0.01),
        const LatLng(0.0, 0.02),
      ];
      final issues = PolygonGeometry.validate(collinear);
      expect(
        issues.any((i) => i.issue == PolygonIssue.zeroArea),
        isTrue,
        reason: 'three collinear points enclose no area',
      );
      expect(
        PolygonGeometry.areaMeters2(collinear),
        closeTo(0.0, 0.01),
        reason: 'area of a degenerate ring is zero',
      );
      // Collinear edges only touch at shared endpoints, which is not an
      // intersection.
      expect(
        issues.any((i) => i.issue == PolygonIssue.selfIntersection),
        isFalse,
      );
    });

    test('reports tooFewVertices for empty, single and two-vertex input', () {
      for (final short in const <List<LatLng>>[
        <LatLng>[],
        [LatLng(0.0, 0.0)],
        [LatLng(0.0, 0.0), LatLng(0.0, 0.01)],
      ]) {
        final issues = PolygonGeometry.validate(short);
        expect(
          issues.any((i) => i.issue == PolygonIssue.tooFewVertices),
          isTrue,
        );
        expect(PolygonGeometry.isValidPolygon(short), isFalse);
      }
    });
  });

  group('pointInside — convex square near Cairo', () {
    // Roughly 100 m x 101 m at latitude 30.
    final square = [
      const LatLng(30.0, 31.0),
      const LatLng(30.0009, 31.0),
      const LatLng(30.0009, 31.00105),
      const LatLng(30.0, 31.00105),
    ];

    test('point in the middle is inside', () {
      expect(
        PolygonGeometry.pointInside(
          const LatLng(30.00045, 31.000525),
          square,
        ),
        isTrue,
      );
    });

    test('point clearly north of the square is outside', () {
      // ~122 m north of the top edge.
      expect(
        PolygonGeometry.pointInside(const LatLng(30.002, 31.000525), square),
        isFalse,
      );
    });

    test('point exactly on an edge midpoint is inside (boundary tolerance)', () {
      final edgeMidpoint = const LatLng(30.0009, 31.000525);
      expect(PolygonGeometry.pointInside(edgeMidpoint, square), isTrue);
      expect(PolygonGeometry.pointOnBoundary(edgeMidpoint, square), isTrue);
    });

    test('point exactly on a vertex is inside (boundary tolerance)', () {
      final corner = const LatLng(30.0009, 31.0);
      expect(PolygonGeometry.pointInside(corner, square), isTrue);
      expect(PolygonGeometry.pointOnBoundary(corner, square), isTrue);
    });

    test('point far from the polygon is not on its boundary', () {
      expect(
        PolygonGeometry.pointOnBoundary(
          const LatLng(30.002, 31.000525),
          square,
        ),
        isFalse,
      );
    });
  });

  group('pointInside — concave L-shape', () {
    final lShape = [
      const LatLng(0.0, 0.0),
      const LatLng(0.002, 0.0),
      const LatLng(0.002, 0.001),
      const LatLng(0.001, 0.001),
      const LatLng(0.001, 0.002),
      const LatLng(0.0, 0.002),
    ];

    test('point inside the notch is outside the polygon', () {
      expect(
        PolygonGeometry.pointInside(const LatLng(0.0015, 0.0015), lShape),
        isFalse,
      );
    });

    test('point in the body of the L is inside', () {
      expect(
        PolygonGeometry.pointInside(const LatLng(0.0005, 0.0005), lShape),
        isTrue,
      );
    });

    test('the L-shape itself validates cleanly', () {
      expect(PolygonGeometry.validate(lShape), isEmpty);
    });
  });

  group('pointInside — irregular non-convex polygon', () {
    final irregular = [
      const LatLng(0.0, 0.0),
      const LatLng(0.004, 0.0),
      const LatLng(0.003, 0.003),
      const LatLng(0.001, 0.002),
      const LatLng(0.0, 0.0025),
    ];

    test('interior samples are inside', () {
      expect(
        PolygonGeometry.pointInside(const LatLng(0.002, 0.001), irregular),
        isTrue,
      );
      expect(
        PolygonGeometry.pointInside(const LatLng(0.0005, 0.001), irregular),
        isTrue,
      );
    });

    test('exterior samples are outside', () {
      // Just above the slanted south-east edge.
      expect(
        PolygonGeometry.pointInside(const LatLng(0.0035, 0.002), irregular),
        isFalse,
      );
      // Far above the whole shape.
      expect(
        PolygonGeometry.pointInside(const LatLng(0.002, 0.004), irregular),
        isFalse,
      );
      // West of the left edge.
      expect(
        PolygonGeometry.pointInside(const LatLng(-0.001, 0.001), irregular),
        isFalse,
      );
    });
  });

  group('areaMeters2', () {
    test('a ~100 m square near Cairo has a ~10,000 m² area', () {
      // 0.0009 deg lat ~ 100.2 m; 0.00105 deg lng at lat 30 ~ 101 m.
      final square = [
        const LatLng(30.0, 31.0),
        const LatLng(30.0009, 31.0),
        const LatLng(30.0009, 31.00105),
        const LatLng(30.0, 31.00105),
      ];
      expect(PolygonGeometry.areaMeters2(square), closeTo(10000, 1000));
    });

    test('vertex order does not change the unsigned area', () {
      final clockwise = [
        const LatLng(30.0, 31.0),
        const LatLng(30.0, 31.00105),
        const LatLng(30.0009, 31.00105),
        const LatLng(30.0009, 31.0),
      ];
      expect(PolygonGeometry.areaMeters2(clockwise), closeTo(10000, 1000));
    });

    test('fewer than three vertices have zero area', () {
      expect(PolygonGeometry.areaMeters2(const []), 0.0);
      expect(
        PolygonGeometry.areaMeters2([
          const LatLng(0.0, 0.0),
          const LatLng(0.0, 0.01),
        ]),
        0.0,
      );
    });
  });

  group('distanceToPolygonMeters', () {
    final square = [
      const LatLng(30.0, 31.0),
      const LatLng(30.0009, 31.0),
      const LatLng(30.0009, 31.00105),
      const LatLng(30.0, 31.00105),
    ];

    test('point ~50 m outside the top edge measures ~50 m', () {
      // 50 m north of the top-edge midpoint: 50 / 111320 deg of latitude.
      final point = LatLng(30.0009 + 50 / 111320.0, 31.000525);
      expect(PolygonGeometry.distanceToPolygonMeters(point, square),
          closeTo(50, 5));
    });

    test('point inside the polygon measures 0', () {
      expect(
        PolygonGeometry.distanceToPolygonMeters(
          const LatLng(30.00045, 31.000525),
          square,
        ),
        0.0,
      );
    });

    test('two-vertex input measures distance to the nearest segment', () {
      final segment = [
        const LatLng(0.0, 0.0),
        const LatLng(0.0, 0.01),
      ];
      final point = const LatLng(0.005, 0.005);
      // 0.005 deg of latitude at the equator ~ 556.6 m.
      expect(
        PolygonGeometry.distanceToPolygonMeters(point, segment),
        closeTo(556.6, 10),
      );
    });
  });

  group('fewer than three vertices', () {
    test('pointInside is always false', () {
      expect(
        PolygonGeometry.pointInside(const LatLng(0.0, 0.0), const []),
        isFalse,
      );
      expect(
        PolygonGeometry.pointInside(
          const LatLng(0.0, 0.0),
          [const LatLng(0.0, 0.0)],
        ),
        isFalse,
      );
      expect(
        PolygonGeometry.pointInside(
          const LatLng(0.0, 0.0),
          [const LatLng(0.0, 0.0), const LatLng(0.0, 0.01)],
        ),
        isFalse,
      );
    });

    test('area is 0', () {
      expect(
        PolygonGeometry.areaMeters2([const LatLng(0.0, 0.0)]),
        0.0,
      );
    });
  });

  group('boundary tolerance', () {
    final square = [
      const LatLng(30.0, 31.0),
      const LatLng(30.0009, 31.0),
      const LatLng(30.0009, 31.00105),
      const LatLng(30.0, 31.00105),
    ];

    test('point ~2 m outside the top edge counts as inside by default', () {
      final point = LatLng(30.0009 + 2 / 111320.0, 31.000525);
      expect(PolygonGeometry.pointInside(point, square), isTrue);
      expect(PolygonGeometry.pointOnBoundary(point, square), isTrue);
    });

    test('point ~10 m outside the top edge is outside by default', () {
      final point = LatLng(30.0009 + 10 / 111320.0, 31.000525);
      expect(PolygonGeometry.pointInside(point, square), isFalse);
      expect(PolygonGeometry.pointOnBoundary(point, square), isFalse);
    });

    test('the same 10 m point is inside with a larger caller tolerance', () {
      final point = LatLng(30.0009 + 10 / 111320.0, 31.000525);
      expect(
        PolygonGeometry.pointInside(point, square, boundaryToleranceMeters: 15),
        isTrue,
      );
      expect(
        PolygonGeometry.pointOnBoundary(point, square, toleranceMeters: 15),
        isTrue,
      );
    });
  });
}
