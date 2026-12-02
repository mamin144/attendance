import 'package:equatable/equatable.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';

/// Three-way range verdict of a measured position against the matched
/// site's own radius, folded together with the GPS accuracy of the fix.
///
/// Accuracy matters because it is an error bound: a fix 90m away with a
/// +/-30m error may well be inside a 100m radius, and a fix 105m away
/// with the same error may well be outside. Treating distance as exact
/// rejected honest employees at the edge of the site.
enum SiteRangeVerdict {
  /// Clearly inside: `d + accuracy <= R` (or `d <= R` when the platform
  /// reported no accuracy at all — the legacy distance-only rule).
  inside,

  /// The accuracy circle straddles the radius, so the fix cannot close
  /// the question either way. The user gets a "you are on the edge"
  /// notice instead of a rejection.
  boundary,

  /// Confidently outside: `d - accuracy > R` with a fix precise enough to
  /// justify a negative verdict.
  outside,
}

/// Result of resolving a GPS position against the active attendance sites.
///
/// Produced once per resolution (single distance calculation) and shared by
/// the cubit (display) and the service (authoritative validation), so the
/// distance math lives in exactly one place.
class SiteMatch extends Equatable {
  /// Nearest active site to the measured position.
  final SiteModel site;

  /// Distance in meters from the position to [site].
  final double distanceMeters;

  /// GPS accuracy (meters, ~1 sigma) of the measured position.
  ///
  /// Null when the platform reported none (or the caller had none to
  /// pass): [rangeVerdict] then degrades to the legacy distance-only
  /// rule, so callers without an accuracy keep today's behavior exactly.
  final double? accuracyMeters;

  const SiteMatch({
    required this.site,
    required this.distanceMeters,
    this.accuracyMeters,
  });

  /// Worst accuracy that may still justify a confident "outside" verdict.
  ///
  /// Mirrors `maxAccuracyForOutsideRejectMeters` in `offline_capture.dart`
  /// (one source of truth per concept, same value): a coarse or cold fix
  /// can report a small error while sitting far from the truth, and
  /// rejecting on it locks a standing employee out of their own site.
  /// Anything coarser is downgraded to [SiteRangeVerdict.boundary].
  static const double maxAccuracyForOutsideRejectMeters = 50.0;

  /// Accuracy-aware verdict of this position against [site]'s zone.
  ///
  /// Circle zones compare against [SiteModel.radiusMeters] exactly as
  /// before. Polygon zones use [distanceMeters] as the distance to the
  /// zone boundary (0 inside — [SiteService.resolveNearest] supplies it),
  /// with the same accuracy gates: only a fix precise enough to justify
  /// a negative verdict produces one.
  SiteRangeVerdict get rangeVerdict {
    if (site.isPolygonZone) {
      return _polygonZoneVerdict;
    }
    final accuracy = accuracyMeters;
    if (accuracy == null) {
      // No accuracy available: legacy distance-only rule, unchanged.
      return distanceMeters <= site.radiusMeters
          ? SiteRangeVerdict.inside
          : SiteRangeVerdict.outside;
    }
    // Clearly inside: even the far edge of the error circle fits.
    if (distanceMeters + accuracy <= site.radiusMeters) {
      return SiteRangeVerdict.inside;
    }
    // Confidently outside: even the near edge of the error circle is
    // beyond the radius, and the fix is precise enough to say so.
    if (distanceMeters - accuracy > site.radiusMeters &&
        accuracy <= maxAccuracyForOutsideRejectMeters) {
      return SiteRangeVerdict.outside;
    }
    // Everything else straddles the boundary: do not guess.
    return SiteRangeVerdict.boundary;
  }

  /// Polygon-zone verdict. [distanceMeters] must already be the distance
  /// to the zone boundary (0 inside); the pin distance is meaningless
  /// against a drawn shape.
  ///
  /// Eligibility is fail-open by the documented tolerance policy: a point
  /// inside the polygon — or within [PolygonGeometry.boundaryToleranceMeters]
  /// of its boundary — is inside. Rejection keeps every accuracy gate:
  /// coarse fixes (or straddling error circles) are [SiteRangeVerdict.boundary],
  /// never a rejection.
  SiteRangeVerdict get _polygonZoneVerdict {
    // Inside the polygon (or within the boundary tolerance): eligible.
    // distanceToPolygonMeters returns 0 inside and the measured distance
    // below for outside points, so this comparison matches
    // [PolygonGeometry.pointInside] exactly.
    if (distanceMeters <= PolygonGeometry.boundaryToleranceMeters) {
      return SiteRangeVerdict.inside;
    }
    final accuracy = accuracyMeters;
    if (accuracy == null) {
      // No accuracy available: legacy distance-only rule, unchanged in
      // spirit — beyond the boundary (and the tolerance) means outside.
      return SiteRangeVerdict.outside;
    }
    // Confidently outside: even the near edge of the error circle is
    // beyond the boundary, and the fix is precise enough to say so.
    if (distanceMeters - accuracy > 0 &&
        accuracy <= maxAccuracyForOutsideRejectMeters) {
      return SiteRangeVerdict.outside;
    }
    // Everything else straddles the boundary: do not guess.
    return SiteRangeVerdict.boundary;
  }

  /// Whether the position counts as inside the site's zone (circle
  /// radius, or the drawn polygon with its boundary tolerance).
  ///
  /// Kept as a getter so every existing reader picks up the
  /// accuracy-aware rule without a call-site change.
  bool get isWithinRadius => rangeVerdict == SiteRangeVerdict.inside;

  @override
  List<Object?> get props => [site, distanceMeters, accuracyMeters];
}
