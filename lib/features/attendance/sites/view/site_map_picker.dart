import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// Full-screen map used to drop a pin for an attendance site.
///
/// OpenStreetMap tiles via [FlutterMap] — no API key and no billing
/// account required, which is why it was chosen over Google Maps.
///
/// Returns the picked [LatLng] to the caller, or null when cancelled.
class SiteMapPicker extends StatefulWidget {
  /// Existing coordinates (edit mode) the map should open on, or null.
  final LatLng? initial;

  const SiteMapPicker({super.key, this.initial});

  /// Opens the picker and resolves to the picked point (null = cancelled).
  static Future<LatLng?> show(BuildContext context, {LatLng? initial}) {
    return Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => SiteMapPicker(initial: initial),
      ),
    );
  }

  @override
  State<SiteMapPicker> createState() => _SiteMapPickerState();
}

class _SiteMapPickerState extends State<SiteMapPicker> {
  /// Fallback when neither an existing site nor a fix is available:
  /// downtown Cairo so the map never opens on the ocean.
  static const _fallbackCenter = LatLng(30.0444, 31.2357);

  late final MapController _mapController;
  late LatLng _picked;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _picked = widget.initial ?? _fallbackCenter;
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _useMyLocation() async {
    if (_locating) return;
    final l = AppLocalizations.of(context)!;
    setState(() => _locating = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        // Bounded: on the web this is a position read with no limit.
        permission = await Geolocator.requestPermission().timeout(
          const Duration(seconds: 15),
        );
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _notify(l.sitesMapPermissionDenied);
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        _notify(l.sitesMapServicesOff);
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      ).timeout(const Duration(seconds: 15));

      final point = LatLng(position.latitude, position.longitude);
      setState(() => _picked = point);
      _mapController.move(point, 17);
    } catch (e) {
      _notify(l.sitesLocationError(friendlyErrorMessage(e)));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.sitesMapTitle),
        actions: [
          IconButton(
            tooltip: l.sitesMapCenter,
            onPressed: _locating ? null : _useMyLocation,
            icon: _locating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location_outlined),
          ),
        ],
      ),
      body: FlutterMap(
        mapController: _mapController,
        options: MapOptions(
          initialCenter: _picked,
          initialZoom: widget.initial == null ? 12 : 16,
          onTap: (_, point) => setState(() => _picked = point),
        ),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.example.attendance',
          ),
          MarkerLayer(
            markers: [
              Marker(
                point: _picked,
                width: 44,
                height: 44,
                // Non-tappable so taps fall through to the map and move
                // the pin instead of being swallowed by the icon.
                child: const Icon(
                  Icons.location_on_rounded,
                  size: 44,
                  color: Colors.redAccent,
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.sitesMapPin(
                  _picked.latitude.toStringAsFixed(6),
                  _picked.longitude.toStringAsFixed(6),
                ),
                textAlign: TextAlign.center,
                style: AppType.numeric(Theme.of(context).textTheme.titleSmall),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                l.sitesMapHint,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(_picked),
                icon: const Icon(Icons.check_rounded),
                label: Text(l.sitesMapUse),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
