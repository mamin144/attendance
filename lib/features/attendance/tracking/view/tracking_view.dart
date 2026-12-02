import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/attendance/tracking/cubit/tracking_cubit.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/attendance/tracking/service/tracking_service.dart';
import 'package:attendance/features/attendance/tracking/view/tracking_position_map_view.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// Admin/manager screen for on-demand location tracking.
///
/// Lists visible employees (admin: all; manager: own department), shows
/// each live request state, and offers Request/Expire actions. All reads
/// are one-shot on manual refresh (plus one short-lived watch after the
/// viewer's own request) — never mass listening. Firestore rules enforce
/// authorization per document; role filtering here is display only.
class TrackingView extends StatelessWidget {
  final UserModel user;
  final TrackingCubit? trackingCubit;

  const TrackingView({super.key, required this.user, this.trackingCubit});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          trackingCubit ??
          TrackingCubit(
            trackingService: TrackingService(),
            authService: AuthService(),
            currentUser: user,
          ),
      child: _TrackingBody(user: user),
    );
  }
}

class _TrackingBody extends StatelessWidget {
  final UserModel user;

  const _TrackingBody({required this.user});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.trackingTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: l.trackingRefresh,
            onPressed: () => context.read<TrackingCubit>().refreshRequests(),
          ),
        ],
      ),
      body: BlocListener<TrackingCubit, TrackingState>(
        listener: (context, state) {
          if (state.errorMessage != null) {
            showAppSnack(
              context,
              state.errorMessage!,
              kind: AppSnackKind.error,
            );
            context.read<TrackingCubit>().clearMessages();
          } else if (state.successMessage != null) {
            showAppSnack(
              context,
              state.successMessage!,
              kind: AppSnackKind.success,
            );
            context.read<TrackingCubit>().clearMessages();
          }
        },
        child: BlocBuilder<TrackingCubit, TrackingState>(
          builder: (context, state) {
            if (!user.isAdmin && !user.isManager) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Text(l.trackingAdminOnly, textAlign: TextAlign.center),
                ),
              );
            }

            if (state.isLoading) {
              return const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: SkeletonList(rows: 4),
              );
            }

            final visible = state.visibleUsersFor(user);
            if (visible.isEmpty) {
              // Error takes precedence over the empty state so directory
              // failures are never masked as "no data".
              final message = state.errorMessage ?? l.trackingNoEmployees;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Text(message, textAlign: TextAlign.center),
                ),
              );
            }

            return RefreshIndicator(
              onRefresh: () => context.read<TrackingCubit>().refreshRequests(),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                itemCount: visible.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, index) {
                  final entry = visible[index];
                  return _EmployeeTrackingCard(
                    employee: entry,
                    request: state.requests[entry.uid],
                    busy: state.busyUid == entry.uid,
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Operations control row — employee, department, request state, location,
/// response time, action. Reads as on-demand verification, not live tracking.
class _EmployeeTrackingCard extends StatelessWidget {
  final UserModel employee;
  final LocationRequest? request;
  final bool busy;

  const _EmployeeTrackingCard({
    required this.employee,
    required this.request,
    required this.busy,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    // Local copy: the answered case needs a promoted (non-null) request
    // inside the button's closure.
    final response = request;
    final status = request?.status;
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
              Expanded(child: Text(employee.name, style: text.titleMedium)),
              const SizedBox(width: AppSpacing.sm),
              StatusBadge.neutral(employee.department),
              const SizedBox(width: AppSpacing.xs),
              _RequestBadge(status: status),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _statusLine(context, request),
            style: AppType.numeric(
              text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => context.read<TrackingCubit>().requestLocation(
                          employee.uid,
                        ),
                  icon: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location_outlined, size: 18),
                  label: Text(l.trackingRequestLocation),
                ),
              ),
              if (status == LocationRequest.pending) ...[
                const SizedBox(width: AppSpacing.sm),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => context.read<TrackingCubit>().expireRequest(
                          employee.uid,
                        ),
                  child: Text(l.trackingExpire),
                ),
              ],
            ],
          ),
          // Same result map the check-in flow shows: verdict, geofence,
          // and the employee's fix. Only offered once a fix exists.
          if (response != null && response.hasResponse) ...[
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => TrackingPositionMapView.show(
                  context,
                  employee: employee,
                  request: response,
                  trackingService: context
                      .read<TrackingCubit>()
                      .trackingService,
                ),
                icon: const Icon(Icons.map_outlined, size: 18),
                label: Text(l.attendanceShowOnMap),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _statusLine(BuildContext context, LocationRequest? request) {
    final l = AppLocalizations.of(context)!;
    if (request == null) return l.trackingNoRequestLine;
    final time = request.respondedAt ?? request.requestedAt;
    final timeText = time == null
        ? ''
        : ' • ${DateFormat('MMM d, HH:mm').format(time)}';
    switch (request.status) {
      case LocationRequest.responded:
        final loc = request.lastKnownLocation;
        final locText = loc == null
            ? ''
            : ' • ${loc.latitude.toStringAsFixed(5)}, '
                  '${loc.longitude.toStringAsFixed(5)}';
        return '${l.trackingResponded}$timeText$locText';
      case LocationRequest.pending:
        return '${l.trackingWaiting}$timeText';
      case LocationRequest.expired:
        return '${l.trackingExpired}$timeText';
      default:
        return request.status;
    }
  }
}

/// Request state as icon + text (never a bare dot).
class _RequestBadge extends StatelessWidget {
  final String? status;

  const _RequestBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    if (status == LocationRequest.responded) {
      // Label differs from the status line ('Responded …') on purpose:
      // badge and line must stay independently findable.
      return StatusBadge.success(l.trackingAnswered);
    }
    if (status == LocationRequest.pending) {
      return StatusBadge.warning(l.trackingPending);
    }
    if (status == LocationRequest.expired) {
      return StatusBadge.neutral(l.trackingExpired);
    }
    return StatusBadge.neutral(l.trackingNoRequest);
  }
}
