import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// What is wrong with a polygon that was proposed as an attendance site
/// boundary. Each value maps to one concrete, fixable defect; a polygon is
/// only usable when [PolygonGeometry.validate] reports none of them.
enum PolygonIssue {
  /// Fewer than three vertices: no closed ring exists at all.
  tooFewVertices,

  /// Two consecutive vertices (or the first and last of the input list)
  /// sit closer than the duplicate threshold, leaving a zero-length edge.
  duplicateConsecutiveVertex,

  /// Two non-adjacent edges of the ring cross each other (bow-tie shape).
  selfIntersection,

  /// The ring encloses (almost) no area — e.g. collinear vertices.
  zeroArea,

  /// A vertex is outside the valid lat/lng ranges or not finite.
  invalidCoordinate,
}

/// A single defect found in a polygon, with the index of the first vertex
/// involved when one can be pinpointed.
class PolygonValidationIssue {
  /// The kind of defect found.
  final PolygonIssue issue;

  /// First offending vertex, when known:
  ///
  /// - [PolygonIssue.invalidCoordinate]: the vertex itself.
  /// - [PolygonIssue.duplicateConsecutiveVertex]: the later vertex of the
  ///   offending pair (for a `first == last` ring, index 0).
  /// - Other issues: null (the defect belongs to the ring as a whole).
  final int? vertexIndex;

  const PolygonValidationIssue(this.issue, {this.vertexIndex});
}

/// Self-contained polygon geometry for attendance site boundaries.
///
/// Pure Dart + latlong2 only: no Firebase, no UI, no map package. All the
/// measurement math lives here so the eligibility rules elsewhere can stay
/// declarative.
///
/// ## Distance approximation
///
/// Boundary distances are computed on a planar equirectangular projection:
/// one degree of latitude is treated as 111320 m everywhere, and one degree
/// of longitude as `111320 * cos(latitude)` at the latitude of the measured
/// point. The error is negligible for attendance zones (tens of metres to a
/// few km across at city latitudes) and grows with latitude and polygon
/// size, which is acceptable here — eligibility is fail-open and still
/// guarded by the accuracy gates.
///
/// ## Vertex conventions
///
/// Callers pass open rings: the first vertex is not repeated at the end.
/// A closed ring (`first == last`) is reported as a
/// [PolygonIssue.duplicateConsecutiveVertex] defect, not silently accepted.
abstract final class PolygonGeometry {
  /// Boundary tolerance policy: a point within this distance of the polygon
  /// boundary counts as INSIDE (fail-open for eligibility; rejection logic is
  /// unchanged and still guarded by the accuracy gates elsewhere).
  static const double boundaryToleranceMeters = 5.0;

  /// Metres per degree of latitude in the equirectangular approximation.
  static const double _metersPerDegLat = 111320.0;

  /// Duplicate vertices closer than this are considered the same point.
  static const double _duplicateThresholdMeters = 0.01;

  /// Ring area below this (m²) is treated as degenerate/zero.
  static const double _zeroAreaThresholdM2 = 0.01;

  /// Mean Earth radius in metres (same constant as Turf's area formula).
  static const double _earthRadiusMeters = 6371008.8;

  /// True when (lat, lng) is inside the valid WGS84 ranges and finite.
  static bool isValidCoordinate(double latitude, double longitude) {
    return latitude.isFinite &&
        latitude >= -90.0 &&
        latitude <= 90.0 &&
        longitude.isFinite &&
        longitude >= -180.0 &&
        longitude <= 180.0;
  }

  /// Every defect in [vertices], in scan order: coordinate problems first,
  /// then shape problems. Empty list means the polygon is usable — see
  /// [isValidPolygon].
  static List<PolygonValidationIssue> validate(List<LatLng> vertices) {
    final issues = <PolygonValidationIssue>[];

    // Coordinates are wrong regardless of the vertex count, so report them
    // even for short lists.
    for (var i = 0; i < vertices.length; i++) {
      final v = vertices[i];
      if (!isValidCoordinate(v.latitude, v.longitude)) {
        issues.add(
          PolygonValidationIssue(
            PolygonIssue.invalidCoordinate,
            vertexIndex: i,
          ),
        );
      }
    }

    if (vertices.length < 3) {
      issues.add(const PolygonValidationIssue(PolygonIssue.tooFewVertices));
      return issues;
    }

    // Consecutive duplicates, including the wrap-around pair of a closed
    // ring (first == last). The later vertex of the pair is reported.
    for (var i = 1; i < vertices.length; i++) {
      if (_vertexDistanceMeters(vertices[i - 1], vertices[i]) <
          _duplicateThresholdMeters) {
        issues.add(
          PolygonValidationIssue(
            PolygonIssue.duplicateConsecutiveVertex,
            vertexIndex: i,
          ),
        );
      }
    }
    if (vertices.length >= 2 &&
        _vertexDistanceMeters(vertices.last, vertices.first) <
            _duplicateThresholdMeters) {
      issues.add(const PolygonValidationIssue(
        PolygonIssue.duplicateConsecutiveVertex,
        vertexIndex: 0,
      ));
    }

    if (_selfIntersects(vertices)) {
      issues.add(const PolygonValidationIssue(PolygonIssue.selfIntersection));
    }

    if (areaMeters2(vertices) < _zeroAreaThresholdM2) {
      issues.add(const PolygonValidationIssue(PolygonIssue.zeroArea));
    }

    return issues;
  }

  /// True when [validate] reports no defects for [vertices].
  static bool isValidPolygon(List<LatLng> vertices) =>
      validate(vertices).isEmpty;

  /// True when [point] lies within [toleranceMeters] of any boundary edge.
  ///
  /// Perpendicular point-to-segment distances are computed on the planar
  /// equirectangular approximation documented on the class (see the class
  /// doc comment for the validity range).
  static bool pointOnBoundary(
    LatLng point,
    List<LatLng> vertices, {
    double toleranceMeters = boundaryToleranceMeters,
  }) {
    for (final edge in _edges(vertices)) {
      if (_segmentDistanceMeters(point, edge.$1, edge.$2) <= toleranceMeters) {
        return true;
      }
    }
    return false;
  }

  /// True when [point] is inside [vertices], with points on or near the
  /// boundary (within [boundaryToleranceMeters]) counting as inside —
  /// fail-open for eligibility.
  ///
  /// The strict interior test is ray casting (even-odd crossing count) on
  /// the closed ring; on-edge and on-vertex points are resolved by the
  /// boundary-tolerance check first, so the ray-cast ambiguity at the
  /// boundary never decides the verdict.
  static bool pointInside(
    LatLng point,
    List<LatLng> vertices, {
    double boundaryToleranceMeters = boundaryToleranceMeters,
  }) {
    if (vertices.length < 3) return false;
    if (pointOnBoundary(
      point,
      vertices,
      toleranceMeters: boundaryToleranceMeters,
    )) {
      return true;
    }
    return _rayCastContains(point, vertices);
  }

  /// Distance in metres from [point] to the polygon boundary, using the
  /// equirectangular approximation documented on the class.
  ///
  /// Returns 0.0 whenever [pointInside] would say inside (i.e. the point is
  /// strictly inside or within the default boundary tolerance). For fewer
  /// than three vertices there is no closed ring: the distance is to the
  /// nearest segment (two vertices), vertex (one), or infinity (none).
  static double distanceToPolygonMeters(LatLng point, List<LatLng> vertices) {
    if (vertices.isEmpty) return double.infinity;

    if (vertices.length < 3) {
      if (vertices.length == 1) {
        return _vertexDistanceMeters(point, vertices.first);
      }
      return _segmentDistanceMeters(point, vertices[0], vertices[1]);
    }

    if (pointInside(point, vertices)) return 0.0;

    var nearest = double.infinity;
    for (final edge in _edges(vertices)) {
      nearest = math.min(
        nearest,
        _segmentDistanceMeters(point, edge.$1, edge.$2),
      );
    }
    return nearest;
  }

  /// Unsigned area of the ring in square metres, using the spherical ring
  /// formula used by Turf:
  ///
  /// `area = |Σ (λ2 − λ1) · (2 + sin φ1 + sin φ2)| · R² / 2`
  ///
  /// with λ (longitude) and φ (latitude) in radians and R = 6371008.8 m.
  /// Returns 0.0 for fewer than three vertices. Degenerate rings
  /// (collinear vertices, duplicates) naturally evaluate to ~0.
  static double areaMeters2(List<LatLng> vertices) {
    if (vertices.length < 3) return 0.0;

    var sum = 0.0;
    for (var i = 0; i < vertices.length; i++) {
      final p1 = vertices[i];
      final p2 = vertices[(i + 1) % vertices.length];
      final deltaLambda = _degToRad(p2.longitude - p1.longitude);
      sum += deltaLambda *
          (2.0 +
              math.sin(_degToRad(p1.latitude)) +
              math.sin(_degToRad(p2.latitude)));
    }
    return sum.abs() * _earthRadiusMeters * _earthRadiusMeters / 2.0;
  }

  // --- internal helpers ---------------------------------------------------

  /// Ring edges as (start, end) pairs: the closed ring for three or more
  /// vertices, the single segment for exactly two, none for one.
  static List<(LatLng, LatLng)> _edges(List<LatLng> vertices) {
    final n = vertices.length;
    if (n == 0 || n == 1) return const [];
    if (n == 2) return [(vertices[0], vertices[1])];
    return [
      for (var i = 0; i < n; i++)
        (vertices[i], vertices[(i + 1) % n]),
    ];
  }

  static double _degToRad(double degrees) => degrees * math.pi / 180.0;

  /// Metres per degree of longitude at [latitude], equirectangular
  /// approximation (see the class doc comment for validity).
  static double _metersPerDegLng(double latitude) =>
      _metersPerDegLat * math.cos(_degToRad(latitude));

  /// Planar great-free — great-circle-free distance between two vertices,
  /// scaled at the latitude of the first point. Only used for the duplicate
  /// threshold, where both points are nearly identical.
  static double _vertexDistanceMeters(LatLng a, LatLng b) {
    final dx = (b.longitude - a.longitude) * _metersPerDegLng(a.latitude);
    final dy = (b.latitude - a.latitude) * _metersPerDegLat;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Perpendicular distance from [point] to the segment [a]-[b] in metres,
  /// on the planar equirectangular approximation centred on [point]'s
  /// latitude (see the class doc comment for validity).
  static double _segmentDistanceMeters(LatLng point, LatLng a, LatLng b) {
    final mLng = _metersPerDegLng(point.latitude);
    final ax = (a.longitude - point.longitude) * mLng;
    final ay = (a.latitude - point.latitude) * _metersPerDegLat;
    final bx = (b.longitude - point.longitude) * mLng;
    final by = (b.latitude - point.latitude) * _metersPerDegLat;

    final abx = bx - ax;
    final aby = by - ay;
    final lengthSquared = abx * abx + aby * aby;
    if (lengthSquared == 0.0) {
      return math.sqrt(ax * ax + ay * ay);
    }
    // Closest point c = a + t * (b - a), with t the projection of the
    // point-relative-to-a vector onto the segment direction. Coordinates
    // here are relative to [point], so (point - a) is (-ax, -ay).
    final t = ((-ax * abx - ay * aby) / lengthSquared).clamp(0.0, 1.0);
    final cx = ax + t * abx;
    final cy = ay + t * aby;
    return math.sqrt(cx * cx + cy * cy);
  }

  /// Even-odd ray casting: count how many ring edges a horizontal ray from
  /// [point] (pointing east) crosses. Odd count = strictly inside. Points
  /// exactly on the ring are handled by the boundary-tolerance check before
  /// this runs, so the classic on-edge ambiguity never reaches here.
  static bool _rayCastContains(LatLng point, List<LatLng> vertices) {
    final px = point.longitude;
    final py = point.latitude;

    var inside = false;
    var j = vertices.length - 1;
    for (var i = 0; i < vertices.length; i++) {
      final xi = vertices[i].longitude;
      final yi = vertices[i].latitude;
      final xj = vertices[j].longitude;
      final yj = vertices[j].latitude;

      if ((yi > py) != (yj > py)) {
        final xIntersection = (xj - xi) * (py - yi) / (yj - yi) + xi;
        if (px < xIntersection) inside = !inside;
      }
      j = i;
    }
    return inside;
  }

  /// Brute-force pairwise segment intersection on the closed ring,
  /// excluding pairs that share a vertex (adjacent edges): touching at a
  /// shared endpoint is not an intersection. Early-exits on the first hit.
  static bool _selfIntersects(List<LatLng> vertices) {
    final n = vertices.length;
    if (n < 3) return false;
    for (var i = 0; i < n; i++) {
      final a1 = vertices[i];
      final a2 = vertices[(i + 1) % n];
      for (var j = i + 1; j < n; j++) {
        // Adjacent edges share a vertex; touching there is not a crossing.
        if (j == i + 1 || (i == 0 && j == n - 1)) continue;
        final b1 = vertices[j];
        final b2 = vertices[(j + 1) % n];
        if (_segmentsCross(a1, a2, b1, b2)) return true;
      }
    }
    return false;
  }

  /// True when two segments properly cross. Purely collinear pairs count
  /// only when their spans strictly overlap; a shared endpoint never
  /// counts. T-junctions (a vertex landing exactly on a non-adjacent edge)
  /// are treated as touching, not crossing, matching the shared-endpoint
  /// policy.
  static bool _segmentsCross(LatLng p1, LatLng p2, LatLng p3, LatLng p4) {
    final d1 = _orientation(p3, p4, p1);
    final d2 = _orientation(p3, p4, p2);
    final d3 = _orientation(p1, p2, p3);
    final d4 = _orientation(p1, p2, p4);

    if (((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
        ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))) {
      return true;
    }
    if (d1 == 0 && d2 == 0 && d3 == 0 && d4 == 0) {
      return _collinearSpansOverlap(p1, p2, p3, p4);
    }
    return false;
  }

  /// Sign of the turn from [a]->[b] to [a]->[c]: 1 counter-clockwise,
  /// -1 clockwise, 0 collinear. Computed in degree space — the crossing
  /// question is topological, so the (anisotropic but monotonic) degree
  /// scaling does not change the answer.
  static int _orientation(LatLng a, LatLng b, LatLng c) {
    final cross = (b.longitude - a.longitude) * (c.latitude - a.latitude) -
        (b.latitude - a.latitude) * (c.longitude - a.longitude);
    if (cross > 0.0) return 1;
    if (cross < 0.0) return -1;
    return 0;
  }

  /// Strict span overlap for two collinear segments: true only when their
  /// projections overlap without merely sharing an endpoint.
  static bool _collinearSpansOverlap(
    LatLng p1,
    LatLng p2,
    LatLng p3,
    LatLng p4,
  ) {
    // Project onto the axis the first segment spans most.
    final alongLongitude =
        (p2.longitude - p1.longitude).abs() >= (p2.latitude - p1.latitude).abs();
    double coordinate(LatLng p) => alongLongitude ? p.longitude : p.latitude;

    final a1 = coordinate(p1);
    final a2 = coordinate(p2);
    final b1 = coordinate(p3);
    final b2 = coordinate(p4);

    return math.max(a1, a2) > math.min(b1, b2) &&
        math.max(b1, b2) > math.min(a1, a2);
  }
}
