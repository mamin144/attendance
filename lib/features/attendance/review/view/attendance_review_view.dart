import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/attendance/offline/attendance_review_request.dart';
import 'package:attendance/features/attendance/offline/attendance_review_store.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/view/position_map_view.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/l10n/app_localizations.dart';

import '../cubit/attendance_review_cubit.dart';
import '../cubit/attendance_review_state.dart';

/// Admin-only screen for reviewing offline `needs_review` attendance.
///
/// What the admin sees is a FROZEN copy of the evidence the employee's
/// device captured (site, coordinates, reason, attempts, photo). Deciding
/// records a verdict on `attendance_review_requests/{eventId}` — it never
/// writes `attendance/` and never changes what the server already
/// accepted. Firestore rules remain the real enforcement; this screen is
/// a convenience layer over them.
class AttendanceReviewView extends StatefulWidget {
  final UserModel user;
  final AttendanceReviewCubit? cubit;

  const AttendanceReviewView({super.key, required this.user, this.cubit});

  @override
  State<AttendanceReviewView> createState() => _AttendanceReviewViewState();
}

class _AttendanceReviewViewState extends State<AttendanceReviewView> {
  late final AttendanceReviewCubit _cubit;

  @override
  void initState() {
    super.initState();
    _cubit =
        widget.cubit ??
        AttendanceReviewCubit(
          store: AttendanceReviewStore(FirebaseFirestore.instance),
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
    return BlocConsumer<AttendanceReviewCubit, AttendanceReviewState>(
      bloc: _cubit,
      listener: (context, state) {
        if (state.errorMessage != null) {
          showAppSnack(context, state.errorMessage!, kind: AppSnackKind.error);
          _cubit.clearMessages();
        } else if (state.successMessage != null) {
          showAppSnack(
            context,
            state.successMessage!,
            kind: AppSnackKind.success,
          );
          _cubit.clearMessages();
        }
      },
      builder: (context, state) {
        final text = Theme.of(context).textTheme;
        final scheme = Theme.of(context).colorScheme;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Attendance review'),
            actions: [
              IconButton(
                tooltip: 'Refresh',
                onPressed: state.isLoading ? null : () => _cubit.load(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () => _cubit.load(),
            child: _buildBody(context, state, text, scheme),
          ),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    AttendanceReviewState state,
    TextTheme text,
    ColorScheme scheme,
  ) {
    if (state.isLoading && state.pending.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: const [SkeletonList(rows: 5)],
      );
    }

    if (state.pending.isEmpty && state.decidedThisSession.isEmpty) {
      if (state.errorMessage != null) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            AppErrorState(
              message: state.errorMessage!,
              onRetry: () => _cubit.load(),
            ),
          ],
        );
      }
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: AppSpacing.xxl),
          AppEmptyState(
            icon: Icons.fact_check_outlined,
            title: 'Nothing to review',
            hint:
                'Offline events waiting for approval will appear here. '
                'Employees must submit them first; this screen only shows '
                'requests the server already holds.',
          ),
        ],
      );
    }

    final pending = state.pending;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: pending.length + state.decidedThisSession.length,
      itemBuilder: (context, index) {
        if (index < pending.length) {
          return _ReviewCard(
            request: pending[index],
            isDeciding: state.isDeciding,
            isSelected: pending[index].eventId == state.selectedEventId,
            onTap: () => _cubit.select(pending[index].eventId),
            onApprove: () => _decide(context, pending[index], approved: true),
            onReject: () => _decide(context, pending[index], approved: false),
          );
        }
        final decided = state.decidedThisSession.values
            .toList()[index - pending.length];
        return _DecidedTile(decision: decided);
      },
    );
  }

  Future<void> _decide(
    BuildContext context,
    AttendanceReviewRequest request, {
    required bool approved,
  }) async {
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final controller = TextEditingController();
        return AlertDialog(
          title: Text(
            approved ? 'Approve this attendance?' : 'Reject this attendance?',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${request.ownerName} — ${request.kind == 'in' ? 'check-in' : 'check-out'}',
                style: Theme.of(dialogContext).textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                DateFormat(
                  'EEE, d MMM yyyy • HH:mm',
                ).format(request.deviceEventTime.toLocal()),
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: controller,
                maxLength: AttendanceReviewCollection.maxDecisionNoteLength,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  helperText: 'Recorded with the decision. Optional.',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(controller.text),
              child: Text(approved ? 'Approve' : 'Reject'),
            ),
          ],
        );
      },
    );

    // Cancel must produce NO write at all.
    if (note == null) return;
    if (!context.mounted) return;
    await _cubit.decide(approved: approved, note: note);
  }
}

/// One pending request: summary always visible, evidence on tap, and the
/// two decision actions gated behind an explicit confirmation step
/// (the dialog in [_decide]).
class _ReviewCard extends StatelessWidget {
  final AttendanceReviewRequest request;
  final bool isDeciding;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  const _ReviewCard({
    required this.request,
    required this.isDeciding,
    required this.isSelected,
    required this.onTap,
    required this.onApprove,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context)!;
    final time = request.deviceEventTime.toLocal();

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: isSelected
            ? Border.all(color: scheme.primary, width: 1.5)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          request.ownerName,
                          style: text.titleMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      StatusBadge.info(
                        request.kind == 'in' ? 'Check-in' : 'Check-out',
                        icon: request.kind == 'in' ? Icons.login : Icons.logout,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${request.department} • '
                    '${DateFormat('EEE, d MMM yyyy • HH:mm').format(time)}',
                    style: text.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Text(
                      'Reason: ${request.reviewReason}',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(height: AppSpacing.lg),
                    Divider(height: 1, color: scheme.outlineVariant),
                    const SizedBox(height: AppSpacing.md),
                    _EvidenceGrid(request: request),
                    // Item 2: the admin can judge the frozen fix against
                    // the frozen zone on the map. The zone is rebuilt
                    // from the request's own frozen copy (site name +
                    // radius), never re-read live, so what is judged is
                    // exactly what was submitted. The map itself judges
                    // nothing (isWithinRadius: null) — the decision is
                    // the admin's alone.
                    const SizedBox(height: AppSpacing.md),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.map_outlined, size: 18),
                        label: Text(l.attendanceShowOnMap),
                        onPressed: () => PositionMapView.show(
                          context,
                          PositionMapData(
                            title: request.ownerName,
                            action: request.kind == 'out'
                                ? 'Check-out review'
                                : 'Check-in review',
                            subject: request.siteName,
                            latitude: request.latitude,
                            longitude: request.longitude,
                            site: SiteModel(
                              id: request.siteId,
                              name: request.siteName,
                              latitude: request.latitude,
                              longitude: request.longitude,
                              radiusMeters: request.siteRadiusMeters,
                              createdBy: 'review',
                              createdAt: request.deviceEventTime,
                            ),
                            isWithinRadius: null,
                          ),
                        ),
                      ),
                    ),
                    if (request.photoUrl != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: Image.network(
                          request.photoUrl!,
                          height: 160,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Text(
                            'Evidence photo could not be loaded.',
                            style: text.bodySmall,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Event id: ${request.eventId}',
                      style: text.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFamily: 'monospace',
                      ),
                    ),
                    if (request.serverDocId.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Server record: ${request.serverDocId}',
                        style: text.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          if (isSelected)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: isDeciding ? null : onApprove,
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.primary,
                      ),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Approve'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: isDeciding ? null : onReject,
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      ),
                      icon: const Icon(Icons.close, size: 18),
                      label: const Text('Reject'),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Key/value evidence grid — every field the admin needs to judge the
/// request without leaving the screen.
class _EvidenceGrid extends StatelessWidget {
  final AttendanceReviewRequest request;

  const _EvidenceGrid({required this.request});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context)!;
    final rows = <MapEntry<String, String>>[
      MapEntry('Site', request.siteName),
      MapEntry(
        'Site radius',
        '${request.siteRadiusMeters.toStringAsFixed(0)} m',
      ),
      MapEntry(
        'Coordinates',
        '${request.latitude.toStringAsFixed(6)}, '
            '${request.longitude.toStringAsFixed(6)}',
      ),
      MapEntry(
        'Day bucket',
        request.dayBucket.toLocal().toString().split(' ').first,
      ),
      MapEntry('Server record', request.serverDocId),
      MapEntry('Attempts before review', '${request.attempts}'),
      MapEntry('Photo', request.photoUrl == null ? '—' : 'Attached'),
      // Verification is a separate dimension from attendance: an offline
      // capture is never face-verified, so it is reported honestly here.
      MapEntry(
        l.attendanceVerificationLabel,
        l.attendanceVerificationNotAttempted,
      ),
      MapEntry(
        'Submitted',
        request.requestedAt == null
            ? '—'
            : DateFormat(
                'd MMM yyyy • HH:mm',
              ).format(request.requestedAt!.toLocal()),
      ),
    ];

    return Column(
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 140,
                  child: Text(row.key, style: text.labelMedium),
                ),
                Expanded(child: Text(row.value, style: text.bodyMedium)),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          l.attendanceVerificationRetiredNote,
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// A decision recorded during this session, shown as a receipt so the
/// admin sees the outcome without waiting for a reload.
class _DecidedTile extends StatelessWidget {
  final AttendanceReviewDecision decision;

  const _DecidedTile({required this.decision});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final approved = decision.status == AttendanceReviewStatus.approved;

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        children: [
          Icon(
            approved ? Icons.check_circle : Icons.cancel,
            color: approved ? scheme.primary : scheme.error,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${approved ? 'Approved' : 'Rejected'} • '
                  '${decision.decidedByName}',
                  style: text.titleSmall,
                ),
                if (decision.decisionNote.isNotEmpty)
                  Text(decision.decisionNote, style: text.bodySmall),
              ],
            ),
          ),
          if (decision.decidedAt != null)
            Text(
              DateFormat('HH:mm').format(decision.decidedAt!.toLocal()),
              style: text.labelSmall,
            ),
        ],
      ),
    );
  }
}
