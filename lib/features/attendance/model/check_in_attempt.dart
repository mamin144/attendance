import 'package:equatable/equatable.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';

/// Outcome of a single check-in / check-out GPS attempt.
///
/// Captured once per request (the fix that was actually sent to the server,
/// the site it was evaluated against, and the verdict) so the UI can show
/// *where* the request happened on a map and whether it fell inside the
/// site's allowed radius.
class CheckInAttempt extends Equatable {
  /// Whether this was a check-in (`true`) or a check-out (`false`).
  final bool isCheckIn;

  /// The exact GPS fix sent with the request (the user's marker).
  final double latitude;
  final double longitude;

  /// Nearest active site the request was evaluated against.
  final SiteModel site;

  /// Distance from [latitude]/[longitude] to [site] at request time.
  final double distanceMeters;

  /// Whether [distanceMeters] was inside [site.radiusMeters].
  final bool isWithinRadius;

  /// Whether the server accepted the request.
  final bool succeeded;

  /// Human readable outcome (success or the error reported).
  final String message;

  /// When the request was evaluated.
  final DateTime timestamp;

  const CheckInAttempt({
    required this.isCheckIn,
    required this.latitude,
    required this.longitude,
    required this.site,
    required this.distanceMeters,
    required this.isWithinRadius,
    required this.succeeded,
    required this.message,
    required this.timestamp,
  });

  /// What to call this attempt in the UI: "Check-in" or "Check-out".
  String get actionLabel => isCheckIn ? 'Check-in' : 'Check-out';

  /// Inside/outside wording for the verdict line.
  String get verdictLabel =>
      isWithinRadius ? 'Inside the allowed area' : 'Outside the allowed area';

  @override
  List<Object?> get props => [
    isCheckIn,
    latitude,
    longitude,
    site,
    distanceMeters,
    isWithinRadius,
    succeeded,
    message,
    timestamp,
  ];
}
