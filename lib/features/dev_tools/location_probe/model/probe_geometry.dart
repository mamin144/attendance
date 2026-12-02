/// Local-only geometry and labelling helpers for the debug Location Probe.
///
/// Everything here is pure Dart: no plugin channel, no platform call, no
/// network. That keeps the probe measurable in unit tests and keeps its maths
/// independent of the shipped attendance path — the probe measures, it never
/// decides acceptance.
library;

import 'dart:math' as math;

/// Mean Earth radius in metres (IUGG).
const double _earthRadiusM = 6371008.8;

double _toRadians(double degrees) => degrees * math.pi / 180.0;

/// Great-circle distance in metres between two points (haversine).
///
/// Used only to turn "how far was the fix from the reference point the tester
/// typed in" into a single number. The coordinates themselves are never
/// stored, printed, or exported.
double distanceMeters({
  required double fromLatitude,
  required double fromLongitude,
  required double toLatitude,
  required double toLongitude,
}) {
  final dLat = _toRadians(toLatitude - fromLatitude);
  final dLng = _toRadians(toLongitude - fromLongitude);
  final lat1 = _toRadians(fromLatitude);
  final lat2 = _toRadians(toLatitude);

  final sinHalfLat = math.sin(dLat / 2);
  final sinHalfLng = math.sin(dLng / 2);
  final a =
      sinHalfLat * sinHalfLat +
      math.cos(lat1) * math.cos(lat2) * sinHalfLng * sinHalfLng;
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return _earthRadiusM * c;
}

/// Short browser label such as `chrome 156.0`, derived from the user agent.
///
/// Returns [browserName] unchanged when no version token is recognisable, so
/// the report never invents a version.
String browserLabel({
  required String browserName,
  required String userAgent,
}) {
  final match = RegExp(
    r'(edg|crios|fxios|chrome|firefox|version)/(\d+(?:\.\d+)?)',
    caseSensitive: false,
  ).firstMatch(userAgent);
  if (match == null) return browserName;
  return '$browserName ${match.group(2)}';
}
