import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/day_rail.dart';
import 'package:attendance/core/widgets/section_header.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/attendance/tracking/service/tracking_service.dart';
import 'package:attendance/features/attendance/view/attempt_map_view.dart';
import 'package:attendance/features/attendance/view/position_map_view.dart';
import 'package:attendance/features/attendance/view/camera_screen.dart';
import 'package:attendance/features/attendance/view/offline_queue_sheet.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/features/face/flow/punch_face_step.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:attendance/l10n/l10n_ext.dart';

class AttendanceTab extends StatelessWidget {
  final UserModel user;
  final AttendanceCubit? attendanceCubit;

  /// Face check before each punch; the company's setting decides whether
  /// it asks for a face at all. Tests inject their own.
  final PunchFaceStep? faceStep;

  const AttendanceTab({
    super.key,
    required this.user,
    this.attendanceCubit,
    this.faceStep,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider<AttendanceCubit>(
      // TrackingService wired here activates the on-demand auto-responder
      // for the signed-in employee (consent + notice apply). Without it,
      // location requests would never be answered.
      create: (_) =>
          attendanceCubit ??
          AttendanceCubit(
            attendanceService: AttendanceService(),
            currentUser: user,
            trackingService: TrackingService(),
          ),
      child: _AttendanceTabContent(
        user: user,
        faceStep: faceStep ?? FacePunchStep.production(),
      ),
    );
  }
}

class _AttendanceTabContent extends StatefulWidget {
  final UserModel user;
  final PunchFaceStep faceStep;

  const _AttendanceTabContent({required this.user, required this.faceStep});

  @override
  State<_AttendanceTabContent> createState() => _AttendanceTabContentState();
}

/// P3: foreground sync triggers live here (tab open + app resume).
/// The engine guard deduplicates overlapping triggers; all outcomes
/// stay inside the existing cubit states/messages.
class _AttendanceTabContentState extends State<_AttendanceTabContent>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AttendanceCubit>().syncIfDue();
      // Have the face models ready before the first tap (web).
      final step = widget.faceStep;
      if (step is FacePunchStep) unawaited(step.warmUp());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<AttendanceCubit>().syncIfDue();
    }
  }

  /// GPS-only path (current approved test mode): validate location and
  /// check in/out directly, no camera. When the photo policy is enabled,
  /// falls back to the preserved camera flow.
  Future<void> _handleAction(
    BuildContext context,
    AttendanceCubit cubit,
    bool isCheckingIn,
  ) async {
    // One punch at a time: repeated taps while one runs do nothing.
    if (_punching) return;
    _punching = true;
    // GPS takes seconds; read it while the face check runs.
    cubit.prefetchLocation();
    // Full-screen loading from the first tap until the punch is done. It
    // sits on the same navigator as the face screens, so they open above
    // it and it covers the buttons the whole time.
    final navigator = Navigator.of(context);
    var overlayOpen = true;
    unawaited(
      showDialog<void>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: _LoadingOverlay(cubit: cubit),
        ),
      ).whenComplete(() => overlayOpen = false),
    );
    try {
      // Identity first: a live face matching this member (when the
      // company requires it). Location, mock-location and device checks
      // follow inside the punch itself.
      final face = await widget.faceStep.run(context, uid: widget.user.uid);
      if (face == null || !context.mounted) return;
      if (AttendanceService.requirePhoto) {
        if (overlayOpen) navigator.pop();
        await _openCamera(context, cubit, isCheckingIn, face);
        return;
      }
      if (isCheckingIn) {
        await cubit.checkIn(face: face);
      } else {
        await cubit.checkOut(face: face);
      }
    } finally {
      if (overlayOpen && navigator.mounted) navigator.pop();
      _punching = false;
    }
  }

  bool _punching = false;

  Future<void> _openCamera(
    BuildContext context,
    AttendanceCubit cubit,
    bool isCheckingIn,
    FaceCheckResult face,
  ) async {
    final hasPermissions = await cubit.ensureLocationReady();

    if (!hasPermissions) {
      if (context.mounted) {
        showAppSnack(
          context,
          AppLocalizations.of(context)!.attendancePermissionTitle,
          kind: AppSnackKind.error,
        );
      }
      return;
    }

    if (context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CameraScreen(
            isCheckingIn: isCheckingIn,
            onPhotoCapture: (photo) {
              if (isCheckingIn) {
                cubit.checkIn(photo: photo, face: face);
              } else {
                cubit.checkOut(photo: photo, face: face);
              }
            },
            onCancel: () => Navigator.pop(context),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<AttendanceCubit>();
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: BlocListener<AttendanceCubit, AttendanceState>(
        listener: (context, state) {
          final l = AppLocalizations.of(context)!;
          if (state.errorMessage != null) {
            // Accuracy-aware range rejections carry a structured verdict:
            // show the localized sentence, not the English service text.
            final rangeText = _rangeMessage(l, state);
            showAppSnack(
              context,
              rangeText ?? state.errorMessage!,
              kind: AppSnackKind.error,
            );
          }
          if (state.successMessage != null) {
            showAppSnack(
              context,
              state.successMessage!,
              kind: AppSnackKind.success,
            );
          }
        },
        child: BlocBuilder<AttendanceCubit, AttendanceState>(
          builder: (context, state) {
            return RefreshIndicator(
              onRefresh: () => cubit.refreshToday(),
              semanticsLabel: l10n.attendanceSwipeRefresh,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StatusHeader(state: state),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    l10n.attendanceSwipeRefresh,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _ReadinessBody(state: state, cubit: cubit),
                  const SizedBox(height: AppSpacing.lg),
                  _ActionStack(context: context, state: state, cubit: cubit),
                  const SizedBox(height: AppSpacing.lg),
                  DayRail(
                    now: DateTime.now(),
                    checkInTime: state.todayRecord?.checkInTime,
                    checkOutTime: state.todayRecord?.checkOutTime,
                  ),
                  _buildAttemptCard(context, state),
                  const SizedBox(height: AppSpacing.xl),
                  _buildHistorySection(context, state),
                  const SizedBox(height: AppSpacing.lg),
                  _PrivacyFootnote(state: state),
                ],
              ),
            ),
          );
        },
      ),
    ),
    );
  }

  /// One dominant action that morphs with state — never two competing CTAs.
  Widget _ActionStack({
    required BuildContext context,
    required AttendanceState state,
    required AttendanceCubit cubit,
  }) {
    final isLoading =
        state.status == AttendanceStatus.loadingLocation ||
        state.status == AttendanceStatus.savingOffline;
    final hasCheckedIn = state.hasCheckedInToday;
    final hasCheckedOut = state.hasCheckedOutToday;
    // P2: a locally saved check-in (no server record yet) drives the
    // buttons exactly like a server one, so offline check-out stays
    // reachable and a second local check-in is not offered.
    final checkedIn = hasCheckedIn || state.hasLocalCheckInToday;
    final checkingOut = checkedIn && !hasCheckedOut;
    final l = AppLocalizations.of(context)!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: isLoading || (checkedIn && !hasCheckedOut)
              ? null
              : () => _handleAction(context, cubit, true),
          icon: Icon(checkingOut ? Icons.check_rounded : Icons.login_rounded),
          label: Text(
            checkedIn ? l.attendanceCheckedIn : l.attendanceCheckInAction,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: isLoading || !checkedIn || hasCheckedOut
              ? null
              : () => _handleAction(context, cubit, false),
          icon: const Icon(Icons.logout_rounded),
          label: Text(
            hasCheckedOut ? l.attendanceCheckedOut : l.attendanceCheckOutAction,
          ),
        ),
      ],
    );
  }

  /// Result card for the last check-in / check-out request: verdict,
  /// distance, and a button that opens the full-screen result map.
  ///
  /// Rendered inline (not auto-opened) so the request flow is never
  /// interrupted and the map is always a deliberate tap away.
  Widget _buildAttemptCard(BuildContext context, AttendanceState state) {
    final attempt = state.lastAttempt;
    if (attempt == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final inRadius = attempt.isWithinRadius;
    final ok = attempt.succeeded && inRadius;
    final l = AppLocalizations.of(context)!;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Container(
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
                Expanded(
                  child: Text(
                    '${attempt.isCheckIn ? l.attendanceCheckInAction : l.attendanceCheckOutAction}'
                    ' • '
                    '${attempt.isWithinRadius ? l.attendanceInsideArea : l.attendanceOutsideArea}',
                    style: text.titleSmall,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                ok
                    ? StatusBadge.verified(
                        inRadius ? l.attendanceInside : l.attendanceRecorded,
                      )
                    : StatusBadge.danger(l.attendanceFailed),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${attempt.latitude.toStringAsFixed(6)}, '
              '${attempt.longitude.toStringAsFixed(6)} • '
              '${DateFormat('HH:mm:ss').format(attempt.timestamp)}',
              style: AppType.numeric(
                text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => AttemptMapView.show(context, attempt),
                icon: const Icon(Icons.map_outlined, size: 18),
                label: Text(l.attendanceShowOnMap),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistorySection(BuildContext context, AttendanceState state) {
    final l = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          overline: l.attendanceLedger,
          title: l.attendanceTodaySummary,
          action: TextButton.icon(
            onPressed: () {
              context.read<AttendanceCubit>().refreshToday();
            },
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(l.commonRefresh),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (state.todayRecord == null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: Theme.of(context).colorScheme.outline),
            ),
            child: Text(
              l.attendanceNoRecordsYet,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          )
        else
          _HistoryCard(record: state.todayRecord!),
      ],
    );
  }
}

/// First-beat status: date, readiness headline, presence.
///
/// Answers "am I ready to check in?" in under a second.
class _StatusHeader extends StatelessWidget {
  final AttendanceState state;

  const _StatusHeader({required this.state});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final status = AppStatusColors.of(context);
    final l = AppLocalizations.of(context)!;

    // Blocking states keep the header neutral ('Attendance') so the
    // dedicated notice below stays the single, unambiguous message.
    final (headline, mark) = switch (state.status) {
      AttendanceStatus.permissionDenied ||
      AttendanceStatus.serviceDisabled ||
      AttendanceStatus.noSites => (l.attendanceTitle, null),
      _ when state.hasCheckedOutToday => (
        l.attendanceDayComplete,
        (Icons.check_circle_outline, status.success),
      ),
      _ when state.hasCheckedInToday => (
        l.attendanceOnTheClock,
        (Icons.timelapse_outlined, status.success),
      ),
      _ => (
        l.attendanceReady,
        (Icons.radio_button_checked_outlined, scheme.primary),
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                DateFormat('EEEE, MMMM d').format(DateTime.now()),
                style: text.labelMedium,
              ),
            ),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: state.isConnected ? status.success : scheme.outline,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              state.isConnected ? l.commonOnline : l.commonOffline,
              style: text.labelMedium,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            if (mark != null) ...[
              Icon(mark.$1, color: mark.$2, size: 26),
              const SizedBox(width: AppSpacing.sm),
            ],
            Expanded(child: Text(headline, style: text.headlineSmall)),
          ],
        ),
      ],
    );
  }
}

class _ReadinessBody extends StatelessWidget {
  final AttendanceState state;
  final AttendanceCubit cubit;

  const _ReadinessBody({required this.state, required this.cubit});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final status = AppStatusColors.of(context);
    final l = AppLocalizations.of(context)!;

    Widget shell({required Widget child}) => Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: child,
    );

    Widget notice({
      required IconData icon,
      required Color color,
      required String title,
      required String message,
      String? actionLabel,
      VoidCallback? onAction,
    }) => shell(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  OutlinedButton(onPressed: onAction, child: Text(actionLabel)),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    if (state.status == AttendanceStatus.permissionDenied) {
      return notice(
        icon: Icons.location_off_rounded,
        color: scheme.error,
        title: l.attendancePermissionTitle,
        message: l.attendancePermissionMessage,
        actionLabel: l.attendanceOpenSettings,
        onAction: () => cubit.openSettings(),
      );
    }

    if (state.status == AttendanceStatus.serviceDisabled) {
      return notice(
        icon: Icons.location_disabled_rounded,
        color: scheme.error,
        title: l.attendanceServiceTitle,
        message: l.attendanceServiceMessage,
        actionLabel: l.attendanceOpenSettings,
        onAction: () => cubit.openSettings(),
      );
    }

    if (state.status == AttendanceStatus.noSites) {
      return notice(
        icon: Icons.place_outlined,
        color: status.warning,
        title: l.attendanceNoSitesTitle,
        message: l.attendanceNoSitesMessage,
      );
    }

    // P2: local capture is in progress.
    if (state.status == AttendanceStatus.savingOffline) {
      return shell(
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(width: AppSpacing.md),
            Text(l.attendanceSavingLocal, style: text.bodyMedium),
          ],
        ),
      );
    }

    // P2: saved locally. The message states explicitly that nothing is
    // server-confirmed; the pending count stays visible here. Offers
    // Sync Now inline since this is the moment pending rows exist.
    if (state.status == AttendanceStatus.savedOffline) {
      return notice(
        icon: Icons.save_outlined,
        color: status.success,
        title: l.attendanceSavedLocalTitle,
        message: state.successMessage ?? l.attendanceSavedLocalMessage,
        actionLabel: state.pendingOfflineCount > 0
            ? l.attendanceSyncNow
            : null,
        onAction: state.pendingOfflineCount > 0
            ? () => cubit.syncNow()
            : null,
      );
    }

    // P2: online submission outcome ambiguous. No duplicate was created
    // locally; the record must be verified when back online.
    if (state.status == AttendanceStatus.unconfirmedWrite) {
      return notice(
        icon: Icons.help_outline_rounded,
        color: status.warning,
        title: l.attendanceUnconfirmedTitle,
        message: state.errorMessage ?? l.attendanceUnconfirmedMessage,
      );
    }

    // P3: sync in progress.
    if (state.status == AttendanceStatus.syncing) {
      return shell(
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(width: AppSpacing.md),
            Text(l.attendanceSyncing, style: text.bodyMedium),
          ],
        ),
      );
    }

    // P3: local queue visibility + manual Sync Now. Pending rows are
    // never presented as confirmed attendance; review rows stay local
    // until an admin review mechanism ships. Details (per-event rows
    // and explicit discard) live in the queue sheet.
    if (state.pendingOfflineCount > 0 || state.reviewOfflineCount > 0) {
      final lines = <String>[];
      if (state.pendingOfflineCount > 0) {
        lines.add(
          l.attendanceQueuePending('${state.pendingOfflineCount}'),
        );
      }
      if (state.reviewOfflineCount > 0) {
        lines.add(
          state.latestReviewReason != null
              ? l.attendanceQueueReviewReason(
                  '${state.reviewOfflineCount}',
                  state.latestReviewReason!,
                )
              : l.attendanceQueueReview('${state.reviewOfflineCount}'),
        );
      }
      return notice(
        icon: Icons.cloud_sync_outlined,
        color: status.warning,
        title: l.attendanceQueueTitle,
        message: lines.join(' '),
        actionLabel: state.pendingOfflineCount > 0
            ? l.attendanceReviewAndSync
            : l.attendanceReviewQueue,
        onAction: () => showOfflineQueueSheet(context),
      );
    }

    // Accuracy-aware range rejection: dedicated card with the localized
    // sentence (errorMessage keeps the English copy for logs/tests).
    if (state.status == AttendanceStatus.error &&
        state.rangeNotice != SiteRangeNotice.none) {
      final boundary = state.rangeNotice == SiteRangeNotice.boundary;
      return notice(
        icon: boundary ? Icons.adjust_outlined : Icons.near_me_outlined,
        color: scheme.error,
        title: boundary ? l.attendanceBoundary : l.attendanceOutside,
        message:
            _rangeMessage(l, state) ?? state.errorMessage ?? '',
      );
    }

    if (state.matchedSite == null) {
      if (state.status == AttendanceStatus.loadingLocation) {
        return shell(
          child: Row(
            children: [
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              const SizedBox(width: AppSpacing.md),
              Text(l.attendanceGettingPosition, style: text.bodyMedium),
            ],
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final site = state.matchedSite!;
    // Site verdict is shown without raw distance meters (item 8).
    // Same rule as the guard: one verdict, one place (inside / boundary /
    // outside). Null (nothing measured) reads as outside-safe `false`
    // through `isWithinSiteRadius`, but here we render the raw verdict
    // so the edge case gets its own copy.
    final verdict = state.siteRangeVerdict ?? SiteRangeVerdict.outside;
    final within = verdict == SiteRangeVerdict.inside;
    final boundary = verdict == SiteRangeVerdict.boundary;

    return shell(
      child: Row(
        children: [
          Icon(
            within
                ? Icons.where_to_vote_outlined
                : boundary
                ? Icons.adjust_outlined
                : Icons.near_me_outlined,
            color: within
                ? status.success
                : boundary
                ? status.warning
                : status.warning,
            size: 22,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(site.name, style: text.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  within
                      ? l.attendanceInsideArea
                      : boundary
                      ? l.attendanceBoundary
                      : l.attendanceOutsideArea,
                  style: AppType.numeric(
                    text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                if (state.positionAccuracy != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    l.attendanceAccuracyPercent(
                      state.positionAccuracy!.toStringAsFixed(0),
                      (((50 - state.positionAccuracy!) / 50 * 100)
                              .clamp(0, 100))
                          .toStringAsFixed(0),
                    ),
                    style: AppType.numeric(
                      text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          IconButton(
            tooltip: l.attendanceShowOnMap,
            icon: const Icon(Icons.map_outlined),
            onPressed: () {
              final site = state.matchedSite;
              if (site == null) return;
              PositionMapView.show(
                context,
                PositionMapData(
                  title: site.name,
                  action: 'Allowed zone',
                  subject: site.name,
                  latitude: site.latitude,
                  longitude: site.longitude,
                  site: site,
                  isWithinRadius: null,
                  showFixMarker: false,
                ),
              );
            },
          ),
          if (state.lastAttempt != null)
            IconButton(
              tooltip: l.attendanceShowOnMap,
              icon: const Icon(Icons.map_outlined),
              onPressed: () =>
                  AttemptMapView.show(context, state.lastAttempt!),
            ),
          within
              ? StatusBadge.success(l.attendanceInside)
              : StatusBadge.warning(
                  boundary ? l.attendanceBoundary : l.attendanceOutside,
                ),
        ],
      ),
    );
  }
}

/// Persistent privacy footnote: location is shared only in response to an
/// authorized on-demand request — never continuously.
class _PrivacyFootnote extends StatelessWidget {
  final AttendanceState state;

  const _PrivacyFootnote({required this.state});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    String? dynamicLine;
    if (state.requestStatus == LocationRequest.pending) {
      dynamicLine = l.attendanceLocationRequested;
    } else if (state.requestStatus == LocationRequest.responded &&
        state.lastSharedAt != null) {
      final t = state.lastSharedAt!;
      final hh = t.hour.toString().padLeft(2, '0');
      final mm = t.minute.toString().padLeft(2, '0');
      dynamicLine = l.attendanceLastSharedAt('$hh:$mm');
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.privacy_tip_outlined,
          size: 16,
          color: scheme.onSurfaceVariant,
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.attendanceLocationSharing, style: text.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Text(
                l.attendanceLocationSharingNote,
                style: text.bodySmall,
              ),
              if (dynamicLine != null)
                Text(
                  dynamicLine,
                  style: AppType.numeric(
                    text.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final AttendanceRecord record;

  const _HistoryCard({required this.record});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    final date = DateFormat('MMM d, y').format(record.date);
    final checkIn = record.checkInTime == null
        ? '--:--'
        : DateFormat('hh:mm a').format(record.checkInTime!);
    final checkOut = record.checkOutTime == null
        ? '--:--'
        : DateFormat('hh:mm a').format(record.checkOutTime!);
    final siteLine = [
      if (record.checkInSiteName != null)
        l.attendanceSiteIn(record.checkInSiteName!),
      if (record.checkOutSiteName != null)
        l.attendanceSiteOut(record.checkOutSiteName!),
    ].join('   ');

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(date, style: text.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l.attendanceCheckInLine(checkIn, checkOut),
                  style: AppType.numeric(
                    text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                if (siteLine.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    siteLine,
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.xs),
                // Verification is shown on its own line so it can never be
                // confused with the attendance status badge below.
                Text(
                  '${l.attendanceVerificationCheckIn}: '
                  '${_verificationStateLabel(l, record.checkInVerification)}',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (record.checkOutTime != null)
                  Text(
                    '${l.attendanceVerificationCheckOut}: '
                    '${_verificationStateLabel(l, record.checkOutVerification)}',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          StatusBadge.info(l.attendanceStatusLabel(record.status)),
        ],
      ),
    );
  }
}

/// Localized label for the in-memory verification state.
///
/// `verified` is reserved and unreachable in WP-02: the label is only shown
/// when the model state really is verified, never inferred from a legacy flag.
String _verificationStateLabel(
  AppLocalizations l,
  AttendanceVerification verification,
) {
  switch (verification.state) {
    case AttendanceVerificationState.notAttempted:
      return l.attendanceVerificationNotAttempted;
    case AttendanceVerificationState.failed:
      return l.attendanceVerificationFailed;
    case AttendanceVerificationState.verified:
      return l.attendanceVerificationVerified;
    case AttendanceVerificationState.unknownLegacy:
      return l.attendanceVerificationUnknownLegacy;
  }
}

/// Localized text for an accuracy-aware range rejection, or null when
/// the error is an ordinary one (caller falls back to `errorMessage`).
///
/// The cubit has no BuildContext, so `errorMessage` stays English and
/// this is where the user-facing sentence is chosen from the structured
/// verdict. Numbers come from `siteRangeVerdict`'s source fields
/// (matchedSite / distanceMeters / positionAccuracy), so the sentence
/// always matches what the guard actually measured.
String? _rangeMessage(AppLocalizations l, AttendanceState state) {
  switch (state.rangeNotice) {
    case SiteRangeNotice.none:
      return null;
    case SiteRangeNotice.boundary:
      final site = state.matchedSite;
      final distance = state.distanceMeters;
      if (site == null || distance == null) return null;
      return l.attendanceRangeBoundary(
        distance.toStringAsFixed(0),
        site.radiusMeters.toStringAsFixed(0),
      );
    case SiteRangeNotice.outside:
      final site = state.matchedSite;
      final distance = state.distanceMeters;
      if (site == null || distance == null) return null;
      return l.attendanceRangeOutside(
        distance.toStringAsFixed(0),
        site.radiusMeters.toStringAsFixed(0),
        site.name,
      );
  }
}


/// Full-screen loading overlay shown during check-in/check-out.
/// Covers the screen for the whole punch: says which step is running,
/// counts the seconds and asks the person to wait, so nobody taps away
/// or closes the page thinking it froze.
class _LoadingOverlay extends StatefulWidget {
  const _LoadingOverlay({required this.cubit});
  final AttendanceCubit cubit;

  @override
  State<_LoadingOverlay> createState() => _LoadingOverlayState();
}

class _LoadingOverlayState extends State<_LoadingOverlay> {
  late final Timer _timer;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  String _step(AppLocalizations l, AttendanceStatus s) => switch (s) {
    AttendanceStatus.loadingLocation => l.punchWaitLocation,
    AttendanceStatus.detecting => l.punchWaitSaving,
    AttendanceStatus.savingOffline => l.punchWaitOffline,
    _ => l.punchWaitPreparing,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface.withValues(alpha: 0.95),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: CircularProgressIndicator(
                  strokeWidth: 4,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              BlocBuilder<AttendanceCubit, AttendanceState>(
                bloc: widget.cubit,
                buildWhen: (a, b) => a.status != b.status,
                builder: (_, state) => Text(
                  _step(l, state.status),
                  key: const Key('punchWaitStep'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                l.punchWaitDontLeave,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                l.punchWaitSeconds(_seconds),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}