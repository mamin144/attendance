import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/attendance/security/cubit/mock_alerts_cubit.dart';
import 'package:attendance/features/attendance/security/model/mock_alert_model.dart';
import 'package:attendance/features/attendance/security/service/mock_alert_service.dart';
import 'package:attendance/features/attendance/security/state/mock_alerts_state.dart';
import 'package:attendance/features/attendance/view/position_map_view.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// Admin-only screen: recent mock-location fraud attempts (item 3).
///
/// Each row is one positively-flagged attempt: who, when, what the
/// device reported, and the map of the reported (fake) fix. Read-only by
/// design — alerts are immutable audit evidence; nothing here mutates.
/// Firestore rules remain the real gate (admin-only read).
class MockAlertsView extends StatefulWidget {
  final UserModel user;
  final MockAlertsCubit? cubit;

  const MockAlertsView({super.key, required this.user, this.cubit});

  @override
  State<MockAlertsView> createState() => _MockAlertsViewState();
}

class _MockAlertsViewState extends State<MockAlertsView> {
  late final MockAlertsCubit _cubit;

  @override
  void initState() {
    super.initState();
    _cubit =
        widget.cubit ??
        MockAlertsCubit(
          service: MockAlertService(firestore: FirebaseFirestore.instance),
          currentUser: widget.user,
        );
    _cubit.load();
  }

  @override
  void dispose() {
    if (widget.cubit == null) _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<MockAlertsCubit, MockAlertsState>(
      bloc: _cubit,
      listener: (context, state) {
        if (state.errorMessage != null) {
          showAppSnack(context, state.errorMessage!, kind: AppSnackKind.error);
          _cubit.clearError();
        }
      },
      builder: (context, state) {
        final l = AppLocalizations.of(context)!;
        final scheme = Theme.of(context).colorScheme;

        return Scaffold(
          appBar: AppBar(
            title: Text(l.mockAlertsTitle),
            centerTitle: true,
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: l.commonRefresh,
                onPressed: _cubit.load,
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: _cubit.load,
            child: _AlertsList(state: state),
          ),
          // Footnote on the immutable, read-only nature of the evidence.
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Icon(Icons.lock_outline, size: 16, color: scheme.outline),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      l.mockAlertsImmutableHint,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AlertsList extends StatelessWidget {
  final MockAlertsState state;

  const _AlertsList({required this.state});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;

    if (state.isLoading && state.alerts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.isEmpty) {
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              children: [
                Icon(
                  Icons.gpp_good_outlined,
                  size: 48,
                  color: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(l.mockAlertsEmpty, textAlign: TextAlign.center),
              ],
            ),
          ),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: state.alerts.length,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.md),
      itemBuilder: (context, index) =>
          _AlertCard(alert: state.alerts[index]),
    );
  }
}

class _AlertCard extends StatelessWidget {
  final MockAlertModel alert;

  const _AlertCard({required this.alert});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final time = alert.reportedAt == null
        ? '—'
        : DateFormat('d MMM, HH:mm').format(alert.reportedAt!);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.gpp_maybe_rounded, color: scheme.error, size: 22),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(alert.name, style: text.titleMedium)),
              StatusBadge.danger(l.attendanceMockLocationTitle),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${alert.department} • ${alert.jobTitle}',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          Text(
            alert.email,
            style: AppType.numeric(
              text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '${alert.isCheckIn ? l.checkIn : l.checkOut} • $time',
            style: text.bodyMedium,
          ),
          Text(
            l.mockAlertsReportedFix(
              alert.latitude.toStringAsFixed(5),
              alert.longitude.toStringAsFixed(5),
            ),
            style: AppType.numeric(
              text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          if (alert.accuracy != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              l.attendanceAccuracyPercent(
                alert.accuracy!.toStringAsFixed(0),
                (((50 - alert.accuracy!) / 50 * 100).clamp(0, 100))
                    .toStringAsFixed(0),
              ),
              style: AppType.numeric(
                text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              icon: const Icon(Icons.map_outlined, size: 18),
              label: Text(l.attendanceShowOnMap),
              onPressed: () => PositionMapView.show(
                context,
                PositionMapData(
                  title: alert.name,
                  action: l.attendanceMockLocationTitle,
                  subject: alert.isCheckIn ? l.checkIn : l.checkOut,
                  latitude: alert.latitude,
                  longitude: alert.longitude,
                  details: [
                    MapDetail(
                      l.mockAlertsFakeLabel,
                      '${alert.latitude.toStringAsFixed(5)}, '
                      '${alert.longitude.toStringAsFixed(5)}',
                    ),
                    MapDetail(
                      l.mockAlertsAccuracyLabel,
                      '±${(alert.accuracy ?? 0).toStringAsFixed(0)} m',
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
