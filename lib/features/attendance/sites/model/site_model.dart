import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';
import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';

/// Attendance site: a named place where check-in/out is accepted.
///
/// The name stored on attendance records is a historical snapshot,
/// so renaming a site never rewrites history.
class SiteModel extends Equatable {
  /// Default radius (meters) used when none is provided.
  static const double defaultRadiusMeters = 100.0;

  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final double radiusMeters;
  final bool isActive;
  final String createdBy;
  final DateTime createdAt;

  /// Zone boundary type: [zoneTypeCircle] (legacy, radius around the pin)
  /// or [zoneTypePolygon] (free-form drawn vertices). Stored explicitly so
  /// the zone kind survives round-trips, but every consumer must treat a
  /// 'polygon' value whose [polygon] is missing/short as a circle —
  /// [isPolygonZone] is the single guard for that.
  static const String zoneTypeCircle = 'circle';
  static const String zoneTypePolygon = 'polygon';

  final String zoneType;

  /// Polygon vertices in drawing order; the ring closes implicitly (the
  /// first vertex is NOT repeated at the end). Empty for circle zones.
  final List<LatLng> polygon;

  const SiteModel({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.radiusMeters = defaultRadiusMeters,
    this.isActive = true,
    required this.createdBy,
    required this.createdAt,
    this.zoneType = zoneTypeCircle,
    this.polygon = const [],
  });

  /// True when positions must be validated against the drawn polygon.
  ///
  /// The legacy circle radius stays mandatory for every site (it is the
  /// offline fallback field), so polygon mode is purely additive: a site
  /// whose polygon was never drawn — or whose stored vertices are unusable
  /// — keeps validating exactly as before.
  bool get isPolygonZone => zoneType == zoneTypePolygon && polygon.length >= 3;

  /// Create from Firestore document.
  factory SiteModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    return SiteModel(
      id: doc.id,
      name: data['name'] as String? ?? '',
      latitude: (data['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (data['longitude'] as num?)?.toDouble() ?? 0.0,
      radiusMeters:
          (data['radiusMeters'] as num?)?.toDouble() ?? defaultRadiusMeters,
      isActive: data['isActive'] as bool? ?? true,
      createdBy: data['createdBy'] as String? ?? '',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      zoneType: data['zoneType'] as String? ?? zoneTypeCircle,
      polygon: _polygonFromFirestore(data['polygon']),
    );
  }

  /// Parses stored vertices (each a `{'lat': double, 'lng': double}` map).
  ///
  /// Purely additive on the wire: old documents have no `polygon` key at
  /// all. Any malformed entry is dropped rather than failing the whole
  /// read, so one bad vertex can never take a site (or its employees)
  /// offline.
  static List<LatLng> _polygonFromFirestore(Object? raw) {
    if (raw is! List) return const [];
    final points = <LatLng>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final lat = (entry['lat'] as num?)?.toDouble();
      final lng = (entry['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) continue;
      points.add(LatLng(lat, lng));
    }
    return points;
  }

  /// Convert to Firestore document (createdAt set by the service with a
  /// server timestamp on create, so it is excluded from updates).
  Map<String, dynamic> toFirestore() {
    return {
      'name': name,
      'latitude': latitude,
      'longitude': longitude,
      'radiusMeters': radiusMeters,
      'isActive': isActive,
      'createdBy': createdBy,
      'createdAt': Timestamp.fromDate(createdAt),
      'zoneType': zoneType,
      // Circle sites deliberately omit `polygon` (keeps existing documents
      // byte-compatible); polygon sites always write the full ring.
      if (polygon.isNotEmpty)
        'polygon': polygon
            .map((p) => {'lat': p.latitude, 'lng': p.longitude})
            .toList(),
    };
  }

  /// Rebuilds a site from the offline cache snapshot (P2).
  ///
  /// Purely additive: existing Firestore paths are untouched. `createdBy`
  /// is not cached (irrelevant to validation) and `createdAt` falls back
  /// to the cache instant for the same reason.
  factory SiteModel.cached({
    required String id,
    required String name,
    required double latitude,
    required double longitude,
    required double radiusMeters,
    required bool isActive,
    required int cachedAtMs,
    List<LatLng> polygon = const [],
    String zoneType = zoneTypeCircle,
  }) {
    return SiteModel(
      id: id,
      name: name,
      latitude: latitude,
      longitude: longitude,
      radiusMeters: radiusMeters,
      isActive: isActive,
      createdBy: '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(cachedAtMs),
      zoneType: zoneType,
      polygon: polygon,
    );
  }

  SiteModel copyWith({
    String? id,
    String? name,
    double? latitude,
    double? longitude,
    double? radiusMeters,
    bool? isActive,
    String? createdBy,
    DateTime? createdAt,
    String? zoneType,
    List<LatLng>? polygon,
  }) {
    return SiteModel(
      id: id ?? this.id,
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      radiusMeters: radiusMeters ?? this.radiusMeters,
      isActive: isActive ?? this.isActive,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      zoneType: zoneType ?? this.zoneType,
      polygon: polygon ?? this.polygon,
    );
  }

  /// Circle-mode copy that drops the polygon (the editor's
  /// "clear polygon" path — lists cannot be cleared through a nullable
  /// copyWith parameter).
  SiteModel asCircleZone() =>
      copyWith(zoneType: zoneTypeCircle, polygon: const []);

  // ---------- Form (text) validation ----------

  static String? validateName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Site name is required';
    }
    return null;
  }

  static String? validateLatitudeText(String? value) {
    final parsed = double.tryParse((value ?? '').trim());
    if (parsed == null || parsed < -90 || parsed > 90) {
      return 'Enter a valid latitude (-90 to 90)';
    }
    return null;
  }

  static String? validateLongitudeText(String? value) {
    final parsed = double.tryParse((value ?? '').trim());
    if (parsed == null || parsed < -180 || parsed > 180) {
      return 'Enter a valid longitude (-180 to 180)';
    }
    return null;
  }

  /// Empty radius means "use the default" and is valid.
  static String? validateRadiusText(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return null;
    final parsed = double.tryParse(text);
    if (parsed == null || parsed <= 0) {
      return 'Enter a radius greater than 0';
    }
    return null;
  }

  // ---------- Service-level (typed) validation ----------

  /// Returns an error message when values are invalid, null when valid.
  static String? validateSite({
    required String name,
    required double latitude,
    required double longitude,
    required double radiusMeters,
  }) {
    if (name.trim().isEmpty) return 'Site name is required';
    if (latitude < -90 || latitude > 90) {
      return 'Latitude must be between -90 and 90';
    }
    if (longitude < -180 || longitude > 180) {
      return 'Longitude must be between -180 and 180';
    }
    if (radiusMeters <= 0) return 'Radius must be greater than 0';
    return null;
  }

  /// Returns a user-facing error message for an unusable polygon zone,
  /// null when the ring is valid and savable.
  ///
  /// One message per [PolygonIssue], first issue wins. The messages stay
  /// English and plain (consistent with [validateSite]); the editor
  /// surfaces them verbatim above the map.
  static String? validateZonePolygon(List<LatLng> vertices) {
    for (final issue in PolygonGeometry.validate(vertices)) {
      switch (issue.issue) {
        case PolygonIssue.tooFewVertices:
          return 'A polygon zone needs at least 3 points';
        case PolygonIssue.invalidCoordinate:
          return 'A polygon point has invalid coordinates';
        case PolygonIssue.duplicateConsecutiveVertex:
          return 'The polygon has two identical consecutive points';
        case PolygonIssue.selfIntersection:
          return 'The polygon boundary crosses itself. Move the points '
              'so the outline is simple';
        case PolygonIssue.zeroArea:
          return 'The polygon has no area. Spread the points apart';
      }
    }
    return null;
  }

  @override
  List<Object?> get props => [
    id,
    name,
    latitude,
    longitude,
    radiusMeters,
    isActive,
    createdBy,
    createdAt,
    zoneType,
    // Equatable deep-compares Iterable props.
    polygon,
  ];
}
