import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/attendance/tracking/service/tracking_service.dart';
import 'package:attendance/features/attendance/view/position_map_view.dart';
import 'package:attendance/features/auth/model/user_model.dart';

/// Full-screen map of an answered location request.
///
/// This is the tracking flavour of the same result map the check-in flow
/// uses ([PositionMapView]): site marker, geofence circle, position
/// marker, an inside/outside verdict, and a details card — here fed by
/// the employee's own fix instead of a check-in attempt.
///
/// The nearest site is resolved once, when this route opens: one read of
/// the sites collection on demand, rather than one per row on every list
/// refresh. Until it lands the map already shows the fix with a progress
/// bar and a `Resolving…` site row. When the company has no active site
/// there is nothing to measure against, so the verdict simply states
/// that a position was recorded.
class TrackingPositionMapView extends StatefulWidget {
  final UserModel employee;
  final LocationRequest request;
  final TrackingService trackingService;

  const TrackingPositionMapView({
    super.key,
    required this.employee,
    required this.request,
    required this.trackingService,
  });

  /// Opens the result map for an answered [request].
  static Future<void> show(
    BuildContext context, {
    required UserModel employee,
    required LocationRequest request,
    required TrackingService trackingService,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => TrackingPositionMapView(
          employee: employee,
          request: request,
          trackingService: trackingService,
        ),
      ),
    );
  }

  @override
  State<TrackingPositionMapView> createState() =>
      _TrackingPositionMapViewState();
}

class _TrackingPositionMapViewState extends State<TrackingPositionMapView> {
  SiteMatch? _match;
  bool _resolving = true;
  String? _resolveError;

  @override
  void initState() {
    super.initState();
    final location = widget.request.lastKnownLocation;
    // The route is only offered for an answered request, but a missing
    // fix must not leave the progress bar running forever.
    if (location == null) {
      _resolving = false;
    } else {
      _resolveNearestSite(location);
    }
  }

  Future<void> _resolveNearestSite(GeoPoint location) async {
    try {
      final match = await widget.trackingService.previewNearestSite(location);
      if (!mounted) return;
      setState(() {
        _match = match;
        _resolving = false;
      });
    } catch (e) {
      // A failed site read must never hide the position itself — the map
      // still shows the fix and the card says the site is unavailable.
      if (!mounted) return;
      setState(() {
        _resolveError = friendlyErrorMessage(e);
        _resolving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.request.lastKnownLocation;
    if (location == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Location response'),
          centerTitle: true,
        ),
        body: const Center(child: Text('No position was shared.')),
      );
    }

    final match = _match;
    return PositionMapView(
      data: PositionMapData(
        title: 'Location response',
        action: 'Location response',
        subject: widget.employee.name,
        latitude: location.latitude,
        longitude: location.longitude,
        site: match?.site,
        isWithinRadius: match?.isWithinRadius,
        resolving: _resolving,
        details: [
          MapDetail('Nearest site', _siteLine),
          if (match != null)
            MapDetail(
              'Distance',
              '${match.distanceMeters.toStringAsFixed(0)} m '
                  '(allowed ${match.site.radiusMeters.toStringAsFixed(0)} m)',
            ),
          MapDetail(
            'Employee position',
            '${location.latitude.toStringAsFixed(6)}, '
                '${location.longitude.toStringAsFixed(6)}',
          ),
          if (widget.request.respondedAt != null)
            MapDetail(
              'Responded',
              DateFormat(
                'yyyy-MM-dd HH:mm:ss',
              ).format(widget.request.respondedAt!),
            ),
          if (_resolveError != null) MapDetail('Error', _resolveError!),
        ],
      ),
    );
  }

  /// Third detail row while the site is unknown: pending, unavailable,
  /// genuinely no site — three different answers, never a blank.
  String get _siteLine {
    if (_match != null) return _match!.site.name;
    if (_resolving) return 'Resolving…';
    if (_resolveError != null) return 'Unavailable';
    return 'No active attendance site';
  }
}
