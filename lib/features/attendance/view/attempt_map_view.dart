import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:attendance/features/attendance/model/check_in_attempt.dart';
import 'package:attendance/features/attendance/view/position_map_view.dart';

/// Full-screen map of a finished check-in / check-out request.
///
/// Draws the site's geofence circle, the exact GPS fix that was sent with
/// the request, and a verdict (inside / outside the allowed radius).
///
/// The screen itself lives in [PositionMapView] — shared with team
/// tracking so both results render identically. This class only turns a
/// [CheckInAttempt] into the shared [PositionMapData].
class AttemptMapView extends StatelessWidget {
  final CheckInAttempt attempt;

  const AttemptMapView({super.key, required this.attempt});

  /// Opens the result map for [attempt].
  static Future<void> show(BuildContext context, CheckInAttempt attempt) {
    return PositionMapView.show(context, attemptData(attempt));
  }

  @override
  Widget build(BuildContext context) {
    return PositionMapView(data: attemptData(attempt));
  }
}

/// Check-in / check-out flavour of the shared [PositionMapData].
///
/// Public so the conversion can be unit-tested without a navigator.
PositionMapData attemptData(CheckInAttempt attempt) {
  return PositionMapData(
    title: '${attempt.actionLabel} location',
    action: attempt.actionLabel,
    subject: attempt.site.name,
    latitude: attempt.latitude,
    longitude: attempt.longitude,
    site: attempt.site,
    isWithinRadius: attempt.isWithinRadius,
    details: [
      MapDetail(
        'Distance',
        '${attempt.distanceMeters.toStringAsFixed(0)} m '
            '(allowed ${attempt.site.radiusMeters.toStringAsFixed(0)} m)',
      ),
      MapDetail(
        'Your position',
        '${attempt.latitude.toStringAsFixed(6)}, '
            '${attempt.longitude.toStringAsFixed(6)}',
      ),
      MapDetail(
        'Time',
        DateFormat('yyyy-MM-dd HH:mm:ss').format(attempt.timestamp),
      ),
      MapDetail('Server', attempt.message),
    ],
  );
}
