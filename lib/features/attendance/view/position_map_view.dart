import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:attendance/core/theme/app_elevation.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';

/// One label/value row rendered in the result map's details card.
class MapDetail extends Equatable {
  final String label;
  final String value;

  const MapDetail(this.label, this.value);

  @override
  List<Object?> get props => [label, value];
}

/// Everything the full-screen result map draws for a single position.
///
/// There is exactly one of these models (and one [PositionMapView]) for
/// every caller — the check-in / check-out attempt and a tracked
/// employee's answered location — so both screens are literally the same
/// widget: the GPS fix, an optional geofence to measure it against, and
/// the detail rows underneath.
class PositionMapData extends Equatable {
  /// AppBar text, e.g. `Check-in location`.
  final String title;

  /// Headline prefix, e.g. `Check-in`, `Check-out`, `Location response`.
  final String action;

  /// Second line of the header: the site's name, or the employee's.
  final String subject;

  /// The GPS fix being shown (the position marker).
  final double latitude;
  final double longitude;

  /// Geofence to draw and to measure [latitude]/[longitude] against.
  /// Null when the position cannot be compared to any site (no active
  /// site exists) — the map then shows the fix on its own.
  final SiteModel? site;

  /// Verdict for [site]. Carries the same "no site" meaning as null.
  final bool? isWithinRadius;

  /// Overrides [verdictLabel] when set — used by the admin zone preview,
  /// where no inside/outside meaning exists.
  final String? verdictText;

  /// Draws the fix (person) marker. False for zone previews, where the
  /// only point on the map is the site itself.
  final bool showFixMarker;

  /// Rows rendered under the header, in order.
  final List<MapDetail> details;

  /// Draws a thin progress bar under the AppBar while an answer is still
  /// being fetched. Purely visual; the map is usable meanwhile.
  final bool resolving;

  const PositionMapData({
    required this.title,
    required this.action,
    required this.subject,
    required this.latitude,
    required this.longitude,
    this.site,
    this.isWithinRadius,
    this.verdictText,
    this.showFixMarker = true,
    this.details = const [],
    this.resolving = false,
  });

  /// Inside/outside wording for the headline. Without a verdict there is
  /// nothing to judge, so the line only states that a position exists.
  String get verdictLabel =>
      verdictText ??
      (isWithinRadius == null
          ? 'Position recorded'
          : isWithinRadius!
          ? 'Inside the allowed area'
          : 'Outside the allowed area');

  /// `Check-in • Inside the allowed area` / `Location response • …`.
  String get headline => '$action • $verdictLabel';

  /// Green when inside, deep orange when outside, blue when there is no
  /// geofence to be inside or outside of.
  Color get accent => isWithinRadius == null
      ? Colors.blue
      : isWithinRadius!
      ? Colors.green
      : Colors.deepOrange;

  IconData get statusIcon => isWithinRadius == null
      ? Icons.location_on_outlined
      : isWithinRadius!
      ? Icons.verified_rounded
      : Icons.error_outline_rounded;

  @override
  List<Object?> get props => [
    title,
    action,
    subject,
    latitude,
    longitude,
    site,
    isWithinRadius,
    verdictText,
    showFixMarker,
    details,
    resolving,
  ];
}

/// Full-screen map of a finished request, shared by check-in/check-out
/// and by team tracking.
///
/// Draws the site's geofence circle when one is known, a marker for the
/// site and one for the GPS fix, and a bottom card with the verdict,
/// distance, coordinates, time and whatever else the caller recorded.
///
/// OpenStreetMap tiles via [FlutterMap] — same provider the site picker
/// uses, so no API key or billing account is needed.
class PositionMapView extends StatelessWidget {
  final PositionMapData data;

  const PositionMapView({super.key, required this.data});

  /// Opens the result map for [data].
  static Future<void> show(BuildContext context, PositionMapData data) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PositionMapView(data: data),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final site = data.site;
    final userPoint = LatLng(data.latitude, data.longitude);
    final sitePoint = site == null
        ? null
        : LatLng(site.latitude, site.longitude);

    // Fits the site and the fix (plus padding) in view on first frame —
    // no controller/timing involved. With no site there is one point, so
    // the camera simply centres on the position.
    final coordinates = sitePoint == null
        ? <LatLng>[userPoint]
        : <LatLng>[sitePoint, userPoint];

    return Scaffold(
      appBar: AppBar(
        title: Text(data.title),
        centerTitle: true,
        bottom: data.resolving
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCameraFit: CameraFit.coordinates(
                coordinates: coordinates,
                padding: const EdgeInsets.fromLTRB(72, 72, 72, 300),
                maxZoom: 17,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.attendance',
              ),
              // The site's allowed zone: polygon (drawn) or circle (radius).
              if (sitePoint != null && site!.isPolygonZone)
                PolygonLayer(
                  polygons: [
                    Polygon(
                      points: site.polygon,
                      color: data.accent.withValues(alpha: 0.14),
                      borderColor: data.accent,
                      borderStrokeWidth: 2,
                    ),
                  ],
                ),
              if (sitePoint != null && !site!.isPolygonZone)
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: sitePoint,
                      radius: site!.radiusMeters,
                      useRadiusInMeter: true,
                      color: data.accent.withValues(alpha: 0.14),
                      borderStrokeWidth: 2,
                      borderColor: data.accent,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (sitePoint != null)
                    Marker(
                      point: sitePoint,
                      width: 44,
                      height: 44,
                      alignment: Alignment.bottomCenter,
                      child: const Icon(
                        Icons.business_rounded,
                        size: 34,
                        color: Colors.blue,
                      ),
                    ),
                  if (data.showFixMarker)
                    Marker(
                      point: userPoint,
                      width: 52,
                      height: 52,
                      alignment: Alignment.bottomCenter,
                      child: Icon(
                        Icons.person_pin_circle_rounded,
                        size: 48,
                        color: data.accent,
                      ),
                    ),
                ],
              ),
            ],
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: _PositionDetailsCard(data: data),
          ),
        ],
      ),
    );
  }
}

/// Bottom card summarizing the request: verdict, subject, and the
/// caller's own detail rows.
class _PositionDetailsCard extends StatelessWidget {
  final PositionMapData data;

  const _PositionDetailsCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = data.accent;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: theme.colorScheme.outline),
        boxShadow: AppElevation.sheet(theme.colorScheme.shadow),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(data.statusIcon, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.headline,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.subject,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final detail in data.details)
            _detailRow(context, detail.label, detail.value),
        ],
      ),
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
