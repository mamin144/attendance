import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// Full-screen editor for drawing an irregular polygon geofence zone.
///
/// Tap the map to add vertices in drawing order; the ring closes
/// implicitly (the geometry engine treats a duplicated closing vertex as
/// an error). Vertices are numbered and draggable; a selected vertex can
/// be deleted. Undo removes the last vertex, Clear removes all.
///
/// Returns the vertex list to the caller via [Navigator.pop], or null
/// when cancelled. The list is returned only when [PolygonGeometry.isValidPolygon]
/// is true.
class ZoneEditorView extends StatefulWidget {
  final List<LatLng> initial;

  const ZoneEditorView({super.key, this.initial = const []});

  static Future<List<LatLng>?> show(
    BuildContext context, {
    List<LatLng> initial = const [],
  }) {
    return Navigator.of(context).push<List<LatLng>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ZoneEditorView(initial: initial),
      ),
    );
  }

  @override
  State<ZoneEditorView> createState() => _ZoneEditorViewState();
}

class _ZoneEditorViewState extends State<ZoneEditorView> {
  static const _fallbackCenter = LatLng(30.0444, 31.2357);

  final MapController _mapController = MapController();
  final GlobalKey _mapKey = GlobalKey();

  late List<LatLng> _vertices;
  int? _selectedIndex;

  @override
  void initState() {
    super.initState();
    _vertices = List<LatLng>.from(widget.initial);
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  String? _validationMessage(AppLocalizations l) {
    if (_vertices.length < 3) {
      return l.zoneEditorNeedThreePoints;
    }
    return SiteModel.validateZonePolygon(_vertices);
  }

  void _addVertex(LatLng point) {
    setState(() {
      _vertices = [..._vertices, point];
      _selectedIndex = null;
    });
  }

  void _deleteSelected() {
    final i = _selectedIndex;
    if (i == null) return;
    setState(() {
      _vertices = [..._vertices]..removeAt(i);
      _selectedIndex = null;
    });
  }

  void _undo() {
    if (_vertices.isEmpty) return;
    setState(() {
      _vertices = _vertices.sublist(0, _vertices.length - 1);
      _selectedIndex = null;
    });
  }

  void _clear() {
    setState(() {
      _vertices = [];
      _selectedIndex = null;
    });
  }

  void _save() {
    if (!PolygonGeometry.isValidPolygon(_vertices)) return;
    Navigator.of(context).pop(List<LatLng>.from(_vertices));
  }

  void _onMarkerDrag(int index, DragUpdateDetails details) {
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(details.globalPosition);
    final camera = MapCamera.of(context);
    final point = camera.unprojectAtZoom(local);
    if (!PolygonGeometry.isValidCoordinate(point.latitude, point.longitude)) {
      return;
    }
    setState(() {
      final next = List<LatLng>.from(_vertices);
      next[index] = point;
      _vertices = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final message = _validationMessage(l);
    final canSave = message == null;
    final area = _vertices.length >= 3
        ? PolygonGeometry.areaMeters2(_vertices)
        : 0.0;

    final center = _vertices.isEmpty ? _fallbackCenter : _vertices.first;

    return Scaffold(
      appBar: AppBar(
        title: Text(l.zoneEditorTitle),
        actions: [
          TextButton(
            onPressed: canSave ? _save : null,
            child: Text(l.zoneEditorSave),
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            key: _mapKey,
            mapController: _mapController,
            options: MapOptions(
              initialCenter: center,
              initialZoom: _vertices.isEmpty ? 12 : 16,
              onTap: (_, point) => _addVertex(point),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.attendance',
              ),
              if (_vertices.length >= 3)
                PolygonLayer(
                  polygons: [
                    Polygon(
                      points: _vertices,
                      color: scheme.primary.withValues(alpha: 0.2),
                      borderColor: scheme.primary,
                      borderStrokeWidth: 2,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  for (var i = 0; i < _vertices.length; i++)
                    Marker(
                      point: _vertices[i],
                      width: 36,
                      height: 36,
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedIndex = i),
                        onPanUpdate: (d) => _onMarkerDrag(i, d),
                        child: Container(
                          decoration: BoxDecoration(
                            color: _selectedIndex == i
                                ? scheme.tertiary
                                : scheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: scheme.surface, width: 2),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${i + 1}',
                            style: text.labelSmall?.copyWith(
                              color: scheme.onPrimary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          Positioned(
            left: AppSpacing.md,
            right: AppSpacing.md,
            bottom: AppSpacing.md,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (message != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: Text(
                          message,
                          style: text.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        Text(
                          l.zoneEditorVertexCount(_vertices.length),
                          style: text.bodyMedium,
                        ),
                        const Spacer(),
                        Text(
                          l.zoneEditorArea(area.toStringAsFixed(0)),
                          style: text.bodyMedium,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _vertices.isEmpty ? null : _undo,
                            icon: const Icon(Icons.undo_rounded),
                            label: Text(l.zoneEditorUndo),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _vertices.isEmpty ? null : _clear,
                            icon: const Icon(Icons.delete_sweep_outlined),
                            label: Text(l.zoneEditorClear),
                          ),
                        ),
                        if (_selectedIndex != null) ...[
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: _deleteSelected,
                              icon: const Icon(Icons.delete_outline),
                              label: Text(l.zoneEditorDeleteVertex),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
