import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/app_scaffold.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/core/widgets/CustomElevatedButton.dart';
import 'package:attendance/core/widgets/textFormField.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/attendance/sites/cubit/sites_cubit.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/attendance/sites/view/site_map_picker.dart';
import 'package:attendance/features/attendance/sites/view/zone_editor_view.dart';
import 'package:attendance/features/attendance/view/position_map_view.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// Admin-only screen for managing attendance sites.
///
/// Follows the existing view conventions: the cubit is provided here
/// (or injected for tests), side effects go through BlocListener,
/// UI rebuilds through BlocBuilder. Non-admins see an access-denied
/// message; Firestore rules remain the real enforcement.
class AdminSitesView extends StatelessWidget {
  final UserModel user;
  final SitesCubit? sitesCubit;

  const AdminSitesView({super.key, required this.user, this.sitesCubit});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          sitesCubit ??
          SitesCubit(siteService: SiteService(), currentUser: user),
      child: _AdminSitesBody(user: user),
    );
  }
}

class _AdminSitesBody extends StatelessWidget {
  final UserModel user;

  const _AdminSitesBody({required this.user});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l.drawerAttendanceSites)),
      floatingActionButton: user.isAdmin
          ? FloatingActionButton.extended(
              onPressed: () =>
                  openSiteForm(context, sitesCubit: context.read<SitesCubit>()),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: Text(l.sitesAdd),
            )
          : null,
      body: BlocListener<SitesCubit, SitesState>(
        listener: (context, state) {
          if (state.errorMessage != null) {
            showAppSnack(
              context,
              state.errorMessage!,
              kind: AppSnackKind.error,
            );
            context.read<SitesCubit>().clearMessages();
          } else if (state.successMessage != null) {
            showAppSnack(
              context,
              state.successMessage!,
              kind: AppSnackKind.success,
            );
            context.read<SitesCubit>().clearMessages();
          }
        },
        child: BlocBuilder<SitesCubit, SitesState>(
          builder: (context, state) {
            if (!user.isAdmin) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Text(
                    l.sitesAdminOnly,
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            if (state.isLoading) {
              return const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: SkeletonList(rows: 3),
              );
            }

            if (state.sites.isEmpty) {
              return AppEmptyState(
                icon: Icons.place_outlined,
                title: l.attendanceNoSitesTitle,
                hint: l.sitesEmptyHint,
                actionLabel: l.sitesAdd,
                onAction: () => openSiteForm(
                  context,
                  sitesCubit: context.read<SitesCubit>(),
                ),
              );
            }

            return RefreshIndicator(
              onRefresh: () async => context.read<SitesCubit>().refreshSites(),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  96,
                ),
                child: AdaptiveColumns(
                  compactColumns: 1,
                  mediumColumns: 2,
                  expandedColumns: 2,
                  children: [
                    for (final site in state.sites) _SiteRow(site: site),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Opens the add/edit site bottom sheet. Shared by the FAB and the edit
/// action so both paths behave identically.
void openSiteForm(
  BuildContext context, {
  required SitesCubit sitesCubit,
  SiteModel? site,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        top: AppSpacing.lg,
      ),
      child: _SiteFormSheet(site: site, sitesCubit: sitesCubit),
    ),
  );
}

/// Operations ledger row — identity, coordinates, radius, status,
/// edit and activate actions. No card chrome; hairlines separate rows.
class _SiteRow extends StatelessWidget {
  final SiteModel site;

  const _SiteRow({required this.site});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      // Item 6: the whole card opens the site's details/edit form; the
      // map/edit/switch controls inside keep their own handlers.
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: () => openSiteForm(
          context,
          sitesCubit: context.read<SitesCubit>(),
          site: site,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(site.name, style: text.titleMedium)),
                site.isActive
                    ? StatusBadge.success(l.statusActive)
                    : StatusBadge.neutral(l.statusInactive),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${site.latitude.toStringAsFixed(5)}, '
              '${site.longitude.toStringAsFixed(5)}',
              style: AppType.numeric(
                text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            Text(
              site.isPolygonZone
                  ? l.sitesZoneVertices('${site.polygon.length}')
                  : l.sitesRadius(site.radiusMeters.toStringAsFixed(0)),
              style: AppType.numeric(
                text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    site.isActive ? l.sitesAccepting : l.sitesPaused,
                    style: text.bodySmall,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.map_outlined),
                  tooltip: l.sitesZoneOnMap,
                  onPressed: () => PositionMapView.show(
                    context,
                    PositionMapData(
                      title: site.name,
                      action: l.sitesZoneOnMap,
                      subject: site.isPolygonZone
                          ? l.sitesZonePolygon
                          : l.sitesZoneCircle,
                      latitude: site.latitude,
                      longitude: site.longitude,
                      site: site,
                      verdictText: site.isPolygonZone
                          ? l.sitesZonePolygon
                          : l.sitesZoneCircle,
                      showFixMarker: false,
                      details: [
                        MapDetail(
                          l.sitesZoneType,
                          site.isPolygonZone
                              ? l.sitesZonePolygon
                              : l.sitesZoneCircle,
                        ),
                        MapDetail(
                          l.sitesZone,
                          site.isPolygonZone
                              ? l.sitesZoneVertices('${site.polygon.length}')
                              : l.sitesRadius(
                                  site.radiusMeters.toStringAsFixed(0),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                Switch(
                  value: site.isActive,
                  onChanged: (value) => context.read<SitesCubit>().setSiteActive(
                    siteId: site.id,
                    isActive: value,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: l.sitesEdit,
                  onPressed: () => openSiteForm(
                    context,
                    sitesCubit: context.read<SitesCubit>(),
                    site: site,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Add/edit site form, grouped: identity, location, radius, actions.
///
/// Coordinates can be filled three ways: typed manually, read from the
/// device GPS ("My location"), or picked by dropping a pin on a map
/// (OpenStreetMap, see [SiteMapPicker]).
class _SiteFormSheet extends StatefulWidget {
  final SiteModel? site;
  final SitesCubit sitesCubit;

  const _SiteFormSheet({required this.sitesCubit, this.site});

  @override
  State<_SiteFormSheet> createState() => _SiteFormSheetState();
}

class _SiteFormSheetState extends State<_SiteFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _latController;
  late final TextEditingController _lngController;
  late final TextEditingController _radiusController;
  bool _saving = false;
  bool _locating = false;
  String _zoneType = SiteModel.zoneTypeCircle;
  List<LatLng> _polygon = const [];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.site?.name ?? '');
    _latController = TextEditingController(
      text: widget.site == null ? '' : widget.site!.latitude.toStringAsFixed(6),
    );
    _lngController = TextEditingController(
      text: widget.site == null
          ? ''
          : widget.site!.longitude.toStringAsFixed(6),
    );
    _radiusController = TextEditingController(
      text: widget.site == null
          ? ''
          : widget.site!.radiusMeters.toStringAsFixed(0),
    );
    if (widget.site != null) {
      _zoneType = widget.site!.zoneType;
      _polygon = List<LatLng>.from(widget.site!.polygon);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _latController.dispose();
    _lngController.dispose();
    _radiusController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.site != null;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(isEdit ? l.sitesEdit : l.sitesAdd, style: text.titleLarge),
              const SizedBox(height: AppSpacing.lg),
              Text(l.sitesSectionSite, style: text.labelMedium),
              const SizedBox(height: AppSpacing.sm),
              CustomTextFormField(
                controller: _nameController,
                hintText: l.sitesNameHint,
                prefixIcon: const Icon(Icons.business_outlined),
                textInputAction: TextInputAction.next,
                validator: SiteModel.validateName,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(l.sitesSectionLocation, style: text.labelMedium),
              const SizedBox(height: AppSpacing.sm),
              CustomTextFormField(
                controller: _latController,
                hintText: l.sitesLatHint,
                prefixIcon: const Icon(Icons.my_location_outlined),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                textInputAction: TextInputAction.next,
                validator: SiteModel.validateLatitudeText,
              ),
              const SizedBox(height: AppSpacing.sm),
              CustomTextFormField(
                controller: _lngController,
                hintText: l.sitesLngHint,
                prefixIcon: const Icon(Icons.my_location_outlined),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                textInputAction: TextInputAction.next,
                validator: SiteModel.validateLongitudeText,
              ),
              const SizedBox(height: AppSpacing.sm),
              // Two shortcuts that fill the coordinate fields above, so
              // validation/saving keep going through the exact same path.
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _locating || _saving ? null : _useMyLocation,
                      icon: _locating
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location_outlined),
                      label: Text(l.sitesMyLocation),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : _pickOnMap,
                      icon: const Icon(Icons.map_outlined),
                      label: Text(l.sitesPickOnMap),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(l.sitesZoneType, style: text.labelMedium),
              const SizedBox(height: AppSpacing.sm),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment<String>(
                    value: SiteModel.zoneTypeCircle,
                    label: Text(l.sitesZoneCircle),
                    icon: const Icon(Icons.radio_button_checked),
                  ),
                  ButtonSegment<String>(
                    value: SiteModel.zoneTypePolygon,
                    label: Text(l.sitesZonePolygon),
                    icon: const Icon(Icons.pentagon_outlined),
                  ),
                ],
                selected: {_zoneType},
                onSelectionChanged: _saving
                    ? null
                    : (selection) => setState(() {
                          _zoneType = selection.first;
                          if (_zoneType == SiteModel.zoneTypeCircle) {
                            _polygon = const [];
                          }
                        }),
              ),
              if (_zoneType == SiteModel.zoneTypePolygon) ...[
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _drawZone,
                  icon: const Icon(Icons.draw_outlined),
                  label: Text(l.sitesDrawZone),
                ),
                if (_polygon.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      l.sitesZoneVertices(_polygon.length),
                      style: text.bodySmall,
                    ),
                  ),
              ],
              const SizedBox(height: AppSpacing.lg),
              Text(l.sitesGeofenceRadius, style: text.labelMedium),
              const SizedBox(height: AppSpacing.sm),
              CustomTextFormField(
                controller: _radiusController,
                hintText: l.sitesRadiusHint(
                  SiteModel.defaultRadiusMeters.toStringAsFixed(0),
                ),
                prefixIcon: const Icon(Icons.radar_outlined),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                validator: SiteModel.validateRadiusText,
              ),
              const SizedBox(height: AppSpacing.lg),
              CustomElevatedButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(isEdit ? l.saveChanges : l.sitesAdd),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Fills lat/lng from the device GPS (same permission flow the
  /// attendance check-in uses, so behaviour matches on the phone).
  Future<void> _useMyLocation() async {
    if (_locating) return;
    final l = AppLocalizations.of(context)!;
    setState(() => _locating = true);
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _notify(l.sitesServicesOff);
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        // Bounded: on the web this is a position read with no limit.
        permission = await Geolocator.requestPermission().timeout(
          const Duration(seconds: 15),
        );
      }
      if (permission == LocationPermission.denied) {
        _notify(l.sitesPermissionDenied);
        return;
      }
      if (permission == LocationPermission.deniedForever) {
        _notify(l.sitesPermissionDeniedForever);
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      ).timeout(const Duration(seconds: 15));

      if (!mounted) return;
      setState(() {
        _latController.text = position.latitude.toStringAsFixed(6);
        _lngController.text = position.longitude.toStringAsFixed(6);
      });
    } catch (e) {
      _notify(l.sitesLocationError(friendlyErrorMessage(e)));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Opens the map picker seeded with whatever coordinates are already in
  /// the form, then writes the dropped pin back into the fields.
  Future<void> _pickOnMap() async {
    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());
    final hasValidPoint =
        lat != null &&
        lng != null &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;

    final picked = await SiteMapPicker.show(
      context,
      initial: hasValidPoint ? LatLng(lat, lng) : null,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _latController.text = picked.latitude.toStringAsFixed(6);
      _lngController.text = picked.longitude.toStringAsFixed(6);
    });
  }

  Future<void> _drawZone() async {
    final picked = await ZoneEditorView.show(context, initial: _polygon);
    if (picked == null || !mounted) return;
    setState(() => _polygon = picked);
  }

  void _notify(String message) {
    if (!mounted) return;
    showAppSnack(context, message, kind: AppSnackKind.error);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _saving = true);
    try {
      final latitude = double.parse(_latController.text.trim());
      final longitude = double.parse(_lngController.text.trim());
      final radiusText = _radiusController.text.trim();
      final radiusMeters = radiusText.isEmpty
          ? SiteModel.defaultRadiusMeters
          : double.parse(radiusText);

      if (widget.site == null) {
        await widget.sitesCubit.createSite(
          name: _nameController.text,
          latitude: latitude,
          longitude: longitude,
          radiusMeters: radiusMeters,
          zoneType: _zoneType,
          polygon: _polygon,
        );
      } else {
        await widget.sitesCubit.updateSite(
          siteId: widget.site!.id,
          name: _nameController.text,
          latitude: latitude,
          longitude: longitude,
          radiusMeters: radiusMeters,
          zoneType: _zoneType,
          polygon: _zoneType == SiteModel.zoneTypePolygon ? _polygon : null,
        );
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
