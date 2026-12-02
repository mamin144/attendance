import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/widgets/section_header.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';

/// On-device attendance queue browser (P4.1 / P7-review).
///
/// Shows the current user's own queued events grouped by local status.
/// Pending rows await a future sync; review rows carry the admin's
/// verdict (approved / rejected / still waiting) once the review round
/// has pulled one down, plus a delivery stamp showing whether the row
/// has reached the server's review queue at all. Synced rows are
/// server-confirmed and shown as a count only.
///
/// Discard is explicit and two-step (button, then confirmation dialog
/// stating the event leaves this device and never counts as
/// server-confirmed attendance). It is offered only while the row is
/// still undecided: once an admin has ruled, the evidence stays put. It
/// affects the local queue only: accepted server records are never
/// touched.
Future<void> showOfflineQueueSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => BlocProvider.value(
      value: context.read<AttendanceCubit>(),
      child: const _OfflineQueueSheet(),
    ),
  );
}

class _OfflineQueueSheet extends StatefulWidget {
  const _OfflineQueueSheet();

  @override
  State<_OfflineQueueSheet> createState() => _OfflineQueueSheetState();
}

class _OfflineQueueSheetState extends State<_OfflineQueueSheet> {
  @override
  void initState() {
    super.initState();
    // Fresh snapshot on every open; the lists below rebuild from it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AttendanceCubit>().refreshQueueSummary();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.xl,
          right: AppSpacing.xl,
          top: AppSpacing.lg,
          bottom:
              MediaQuery.of(context).viewInsets.bottom + AppSpacing.xl,
        ),
        child: BlocBuilder<AttendanceCubit, AttendanceState>(
          builder: (context, state) {
            final cubit = context.read<AttendanceCubit>();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 48,
                    height: 5,
                    decoration: BoxDecoration(
                      color: scheme.outline,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text('On-device queue', style: text.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Saved on this phone only — never shown as confirmed '
                  'server attendance.',
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                // Full local status picture: every state the queue model
                // actually has, so pending is never confused with synced.
                Text(
                  'Pending ${state.pendingOfflineCount} • '
                  'Syncing ${state.syncingCount} • '
                  'Synced ${state.syncedCount} • '
                  'Review ${state.reviewOfflineCount}',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                // Where the review queue actually stands: delivery
                // receipts and verdicts are separate facts, so they are
                // reported separately ("sent" never reads as "decided").
                if (state.reviewOfflineCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      'Sent ${state.reviewSubmittedCount} • '
                      'Approved ${state.reviewApprovedCount} • '
                      'Rejected ${state.reviewRejectedCount} • '
                      'Waiting ${state.reviewUndecidedCount}',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.lg),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Driven by the count, not the (capped) row list:
                        // a queue of more rows than the cap still syncs.
                        if (state.pendingOfflineCount > 0) ...[
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () => cubit.syncNow(),
                              icon: const Icon(Icons.cloud_sync_outlined),
                              label: Text(
                                'Sync now (${state.pendingOfflineCount} pending)',
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                        if (state.pendingEvents.isNotEmpty) ...[
                          const SectionHeader(title: 'Awaiting sync'),
                          const SizedBox(height: AppSpacing.sm),
                          for (final event in state.pendingEvents)
                            _QueueRow(
                              event: event,
                              trailing: StatusBadge.neutral('Pending'),
                            ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        if (state.reviewEvents.isNotEmpty) ...[
                          const SectionHeader(title: 'Needs review'),
                          const SizedBox(height: AppSpacing.sm),
                          for (final event in state.reviewEvents)
                            _QueueRow(
                              event: event,
                              trailing: _reviewBadge(event),
                              note: event.adminDecision == null &&
                                      event.reviewRequestSubmittedAtMs != null
                                  ? 'Sent to admin • awaiting verdict'
                                  : null,
                              // Discard is offered only while the row is
                              // undecided: an admin's verdict is one-way,
                              // and the evidence it ruled on stays put.
                              onDiscard: event.adminDecision == null
                                  ? () => _confirmDiscard(
                                      context,
                                      cubit,
                                      event,
                                    )
                                  : null,
                            ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        if (state.pendingOfflineCount == 0 &&
                            state.pendingEvents.isEmpty &&
                            state.reviewEvents.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.lg,
                            ),
                            child: Text(
                              state.syncedCount > 0
                                  ? 'Queue is empty. ${state.syncedCount} '
                                        'event(s) confirmed on the server.'
                                  : 'Queue is empty. Nothing is waiting on '
                                        'this device.',
                              style: text.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Badge for one review row, straight from its own persisted verdict.
  /// Text + icon, never color alone, and "Review" keeps its exact
  /// wording while the row is undecided.
  Widget _reviewBadge(OfflineEvent event) {
    switch (event.adminDecision) {
      case OfflineAdminDecision.approved:
        return StatusBadge.success('Approved');
      case OfflineAdminDecision.rejected:
        return StatusBadge.danger('Rejected');
      case null:
        return StatusBadge.warning('Review');
    }
  }

  Future<void> _confirmDiscard(
    BuildContext context,
    AttendanceCubit cubit,
    OfflineEvent event,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        final text = Theme.of(dialogContext).textTheme;
        return AlertDialog(
          title: const Text('Discard this event?'),
          content: Text(
            'It will be removed from this device and will never count '
            'as server-confirmed attendance. This cannot be undone.',
            style: text.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Discard'),
            ),
          ],
        );
      },
    );
    if (confirmed == true && context.mounted) {
      await cubit.discardEvent(event.eventId);
    }
  }
}

class _QueueRow extends StatelessWidget {
  final OfflineEvent event;
  final Widget trailing;
  final VoidCallback? onDiscard;

  /// Optional provenance line (e.g. "Sent to admin • awaiting verdict"),
  /// rendered under the reason so delivery is never read as a verdict.
  final String? note;

  const _QueueRow({
    required this.event,
    required this.trailing,
    this.onDiscard,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final when = DateTime.fromMillisecondsSinceEpoch(
      event.deviceEventTimeMs,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                event.kind == OfflineEventKind.checkIn
                    ? Icons.login_rounded
                    : Icons.logout_rounded,
                size: 18,
                color: scheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '${event.kind == OfflineEventKind.checkIn ? 'Check-in' : 'Check-out'}'
                  ' • ${DateFormat('MMM d, HH:mm').format(when)}',
                  style: text.titleSmall,
                ),
              ),
              trailing,
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${event.siteName} • ${event.dayBucket}',
            style: text.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (event.reviewReason != null) ...[
            const SizedBox(height: 2),
            Text(
              event.reviewReason!,
              style: text.bodySmall?.copyWith(color: scheme.error),
            ),
          ],
          if (note != null) ...[
            const SizedBox(height: 2),
            Text(
              note!,
              style: text.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (onDiscard != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: onDiscard,
                child: Text(
                  'Discard locally',
                  style: TextStyle(color: scheme.error),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
