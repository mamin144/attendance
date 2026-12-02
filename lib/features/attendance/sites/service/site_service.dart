import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';

/// Thrown when site resolution runs with zero active sites.
///
/// Typed (instead of message matching) so callers can route it to a
/// dedicated state without fragile string checks.
class NoActiveSitesException extends AppException {
  NoActiveSitesException()
    : super(message: 'No active attendance sites. Contact your admin.');
}

/// Base class for the accuracy-aware range outcomes, carrying every number
/// the UI needs to render an accurate, localized message.
///
/// `message` stays English (tests and logs assert on it); the localized
/// copy is produced in the widget layer from these fields via
/// `AttendanceState.rangeNotice`.
abstract class SiteRangeException extends AppException {
  /// Display name of the matched site.
  final String siteName;

  /// Meters from the measured position to [siteName].
  final double distanceMeters;

  /// The site's allowed radius in meters.
  final double radiusMeters;

  /// GPS accuracy of the fix in meters, when the platform reported one.
  final double? accuracyMeters;

  SiteRangeException({
    required super.message,
    required this.siteName,
    required this.distanceMeters,
    required this.radiusMeters,
    this.accuracyMeters,
    super.code,
  });
}

/// The accuracy circle straddles the radius: neither inside nor outside
/// can be proven, so the user is told they are on the edge instead of
/// being rejected as absent.
class SiteBoundaryException extends SiteRangeException {
  SiteBoundaryException({
    required super.siteName,
    required super.distanceMeters,
    required super.radiusMeters,
    super.accuracyMeters,
  }) : super(
         message: 'You are on the edge of the allowed range for $siteName '
             '($distanceMeters m from a $radiusMeters m radius, GPS '
             'accuracy $accuracyMeters m). Move closer and try again.',
         code: 'site-boundary',
       );

  /// Polygon-zone variant. [distanceMeters] is the distance to the zone
  /// boundary (not a pin radius); [radiusMeters] carries the boundary
  /// tolerance for the shared evidence fields but is not quoted — the
  /// drawn shape has no radius.
  SiteBoundaryException.polygon({
    required super.siteName,
    required super.distanceMeters,
    required super.accuracyMeters,
  }) : super(
         radiusMeters: PolygonGeometry.boundaryToleranceMeters,
         message: 'You are on the edge of the allowed range for $siteName '
             '($distanceMeters m from the zone boundary, GPS accuracy '
             '$accuracyMeters m). Move closer and try again.',
         code: 'site-boundary',
       );
}

/// Confidently outside the site's zone (coarse fixes never reach this
/// verdict — see [SiteMatch.maxAccuracyForOutsideRejectMeters]).
///
/// The message must keep the phrase 'outside the allowed range' and the
/// site name: widget tests assert on both.
class OutsideSiteRangeException extends SiteRangeException {
  OutsideSiteRangeException({
    required super.siteName,
    required super.distanceMeters,
    required super.radiusMeters,
    super.accuracyMeters,
  }) : super(
         message: 'You are outside the allowed range for $siteName '
             '($distanceMeters m away, allowed ${radiusMeters}m).',
         code: 'outside-site-range',
       );

  /// Polygon-zone variant (same invariants as [SiteBoundaryException.polygon]).
  OutsideSiteRangeException.polygon({
    required super.siteName,
    required super.distanceMeters,
    super.accuracyMeters,
  }) : super(
         radiusMeters: PolygonGeometry.boundaryToleranceMeters,
         message: 'You are outside the allowed range for $siteName '
             '($distanceMeters m beyond the zone boundary).',
         code: 'outside-site-range',
       );
}

/// Service handling attendance-site CRUD.
///
/// Follows the existing service conventions: constructor injection of
/// Firestore, AppException error mapping, no UI dependencies.
///
/// Free-tier notes: site reads are bounded (limit 100; sites are tens at
/// most), no polling, no background writes. `watchActiveSites` uses a
/// single-field equality filter (no composite index required).
class SiteService {
  // Nullable override + lazy default keeps the existing
  // `SiteService({firestore})` convention while allowing test fakes to
  // subclass without touching FirebaseFirestore.instance.
  final FirebaseFirestore? _firestoreOverride;

  SiteService({FirebaseFirestore? firestore}) : _firestoreOverride = firestore;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  CollectionReference get _sites =>
      _firestore.companyCollection(AppConstants.sitesCollection);

  /// Real-time stream of active sites only, sorted by name client-side
  /// (avoids a composite index on isActive+name).
  Stream<List<SiteModel>> watchActiveSites() {
    try {
      return _sites
          .where('isActive', isEqualTo: true)
          .snapshots()
          .map((snap) {
            final sites = snap.docs
                .map((d) => SiteModel.fromFirestore(d))
                .toList();
            sites.sort((a, b) => a.name.compareTo(b.name));
            return sites;
          })
          .handleError(
            (e) => throw AppException(
              message: 'Failed to load sites. ${friendlyErrorMessage(e)}',
              originalException: e,
            ),
          );
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to load sites. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Real-time stream of all sites (admin management), bounded.
  Stream<List<SiteModel>> watchAllSites() {
    try {
      return _sites
          .limit(100)
          .snapshots()
          .map((snap) {
            final sites = snap.docs
                .map((d) => SiteModel.fromFirestore(d))
                .toList();
            sites.sort((a, b) => a.name.compareTo(b.name));
            return sites;
          })
          .handleError(
            (e) => throw AppException(
              message: 'Failed to load sites. ${friendlyErrorMessage(e)}',
              originalException: e,
            ),
          );
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to load sites. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// One-time fetch, bounded. Used where a live listener is not needed.
  Future<List<SiteModel>> getSites({bool activeOnly = false}) async {
    try {
      Query query = _sites.limit(100);
      if (activeOnly) {
        query = _sites.where('isActive', isEqualTo: true).limit(100);
      }
      final snap = await query.get();
      final sites = snap.docs.map((d) => SiteModel.fromFirestore(d)).toList();
      sites.sort((a, b) => a.name.compareTo(b.name));
      return sites;
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to load sites. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Create a site. `createdBy` must be the admin's own UID (rules verify).
  /// `createdAt` uses a server timestamp (rules verify).
  ///
  /// Polygon zones ([zoneType] = [SiteModel.zoneTypePolygon]) must carry a
  /// valid [polygon]; the ring is validated before any write. Circle
  /// zones ignore [polygon] entirely and write no polygon field, keeping
  /// legacy documents byte-compatible.
  Future<String> createSite({
    required String name,
    required double latitude,
    required double longitude,
    double radiusMeters = SiteModel.defaultRadiusMeters,
    required String createdBy,
    String zoneType = SiteModel.zoneTypeCircle,
    List<LatLng> polygon = const [],
  }) async {
    try {
      final error = SiteModel.validateSite(
        name: name,
        latitude: latitude,
        longitude: longitude,
        radiusMeters: radiusMeters,
      );
      if (error != null) throw AppException(message: error);
      if (zoneType == SiteModel.zoneTypePolygon) {
        final polygonError = SiteModel.validateZonePolygon(polygon);
        if (polygonError != null) throw AppException(message: polygonError);
      }

      final doc = await _sites.add({
        'name': name.trim(),
        'latitude': latitude,
        'longitude': longitude,
        'radiusMeters': radiusMeters,
        'isActive': true,
        'createdBy': createdBy,
        'createdAt': FieldValue.serverTimestamp(),
        'zoneType': zoneType,
        if (zoneType == SiteModel.zoneTypePolygon)
          'polygon': polygon
              .map((p) => {'lat': p.latitude, 'lng': p.longitude})
              .toList(),
      });
      return doc.id;
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }

  /// Update editable fields only. History (createdBy/createdAt) and the
  /// active flag are never touched here (see [setSiteActive]).
  ///
  /// Zone fields are additive and optional: passing a null [zoneType]
  /// leaves the stored zone untouched (an existing polygon keeps its
  /// vertices across plain radius/name edits). Passing
  /// [SiteModel.zoneTypePolygon] requires a valid [polygon]; switching
  /// back to circle removes the stored polygon field.
  Future<void> updateSite({
    required String siteId,
    required String name,
    required double latitude,
    required double longitude,
    required double radiusMeters,
    String? zoneType,
    List<LatLng>? polygon,
  }) async {
    try {
      final error = SiteModel.validateSite(
        name: name,
        latitude: latitude,
        longitude: longitude,
        radiusMeters: radiusMeters,
      );
      if (error != null) throw AppException(message: error);

      final updates = <String, Object?>{
        'name': name.trim(),
        'latitude': latitude,
        'longitude': longitude,
        'radiusMeters': radiusMeters,
      };
      if (zoneType != null) {
        updates['zoneType'] = zoneType;
        if (zoneType == SiteModel.zoneTypePolygon) {
          final polygonError =
              SiteModel.validateZonePolygon(polygon ?? const []);
          if (polygonError != null) throw AppException(message: polygonError);
          updates['polygon'] = (polygon ?? const [])
              .map((p) => {'lat': p.latitude, 'lng': p.longitude})
              .toList();
        } else {
          // Back to circle: the polygon field must actually leave the
          // document, not just be omitted from this update.
          updates['polygon'] = FieldValue.delete();
        }
      } else if (polygon != null) {
        // Vertices update without an explicit zone type: the caller is
        // redrawing an existing polygon zone.
        final polygonError = SiteModel.validateZonePolygon(polygon);
        if (polygonError != null) throw AppException(message: polygonError);
        updates['polygon'] = polygon
            .map((p) => {'lat': p.latitude, 'lng': p.longitude})
            .toList();
      }

      await _sites.doc(siteId).update(updates);
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }

  /// Activate/deactivate a site. Deactivation is the only removal path;
  /// hard delete is forbidden by Firestore rules.
  Future<void> setSiteActive({
    required String siteId,
    required bool isActive,
  }) async {
    try {
      await _sites.doc(siteId).update({'isActive': isActive});
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }

  /// Pure nearest-site resolution over an explicit site list.
  ///
  /// No Firestore, no platform channels ([Geolocator.distanceBetween] is
  /// synchronous math), so this is directly unit-testable. Throws when
  /// no active site exists. Deterministic rule: nearest active site wins;
  /// ties resolve to the first site in the given order.
  /// Inactive sites are never valid and never returned.
  ///
  /// [accuracyMeters] is the GPS accuracy of the fix; null keeps the
  /// legacy distance-only verdict (see [SiteMatch.rangeVerdict]).
  ///
  /// Nearest-site SELECTION always uses the pin distance (unchanged
  /// deterministic rule — the pin stays every site's anchor and the
  /// offline fallback). For polygon zones, the returned [SiteMatch]'s
  /// [SiteMatch.distanceMeters] is instead the distance to the zone
  /// boundary (0 inside), because the verdict and the user-facing
  /// distances are meaningful against the drawn shape, not the pin.
  static SiteMatch resolveNearest({
    required double latitude,
    required double longitude,
    required List<SiteModel> sites,
    double? accuracyMeters,
  }) {
    final active = sites.where((s) => s.isActive).toList();
    if (active.isEmpty) {
      throw NoActiveSitesException();
    }

    SiteModel? nearest;
    var nearestDistance = double.infinity;
    for (final site in active) {
      final distance = Geolocator.distanceBetween(
        site.latitude,
        site.longitude,
        latitude,
        longitude,
      );
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = site;
      }
    }

    final matched = nearest!;
    final zoneDistance = matched.isPolygonZone
        ? PolygonGeometry.distanceToPolygonMeters(
            LatLng(latitude, longitude),
            matched.polygon,
          )
        : nearestDistance;
    return SiteMatch(
      site: matched,
      distanceMeters: zoneDistance,
      accuracyMeters: accuracyMeters,
    );
  }
}
