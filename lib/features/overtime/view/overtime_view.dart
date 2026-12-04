import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/overtime/cubit/overtime_cubit.dart';
import 'package:attendance/features/overtime/cubit/overtime_state.dart';
import 'package:attendance/features/overtime/model/overtime_session.dart';
import 'package:attendance/l10n/app_localizations.dart';

class OvertimeView extends StatefulWidget {
  final UserModel user;
  const OvertimeView({super.key, required this.user});

  @override
  State<OvertimeView> createState() => _OvertimeViewState();
}

class _OvertimeViewState extends State<OvertimeView> {
  late final OvertimeCubit _cubit;
  final _reasonCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cubit = OvertimeCubit(user: widget.user);
    _cubit.load();
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l.overtimeTitle)),
      body: BlocConsumer<OvertimeCubit, OvertimeState>(
        bloc: _cubit,
        listener: (ctx, st) {
          if (st.errorMessage != null) {
            ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(st.errorMessage!)));
          }
          if (st.successMessage != null) {
            ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(st.successMessage!)));
            _reasonCtrl.clear();
          }
        },
        builder: (ctx, st) {
          final active = _cubit.activeSession;
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              Text(l.overtimeSubmit, style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              TextField(controller: _reasonCtrl, decoration: InputDecoration(labelText: l.overtimeReason)),
              const SizedBox(height: AppSpacing.md),
              if (active == null)
                FilledButton.icon(
                  onPressed: st.status == OvertimeUiStatus.submitting
                      ? null
                      : () => _cubit.startOvertime(reason: _reasonCtrl.text.trim()),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(st.status == OvertimeUiStatus.submitting ? l.overtimeSubmitting : l.overtimeStartAction),
                )
              else
                FilledButton.icon(
                  onPressed: st.status == OvertimeUiStatus.submitting
                      ? null
                      : () => _cubit.endOvertime(active),
                  icon: const Icon(Icons.stop),
                  label: Text(st.status == OvertimeUiStatus.submitting ? l.overtimeSubmitting : l.overtimeEndAction),
                ),
              if (active != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text('${l.overtimeStartedAt}: ${active.startTime}', style: Theme.of(ctx).textTheme.bodySmall),
              ],
              const SizedBox(height: AppSpacing.lg),
              // Reviewers: who is working overtime at this moment.
              if (_cubit.othersInProgress.isNotEmpty) ...[
                Text(
                  l.overtimeNowTitle,
                  key: const Key('overtimeNow'),
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                ..._cubit.othersInProgress.map(
                  (s) => _OvertimeCard(session: s, cubit: _cubit, canReview: false),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
              Text(l.overtimeListTitle, style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              if (st.status == OvertimeUiStatus.loading)
                const Center(child: CircularProgressIndicator())
              else if (st.items.where((s) => !s.isActive).isEmpty)
                Text(l.overtimeEmpty)
              else
                ...st.items.where((s) => !s.isActive).map(
                      (s) => _OvertimeCard(session: s, cubit: _cubit, canReview: _cubit.canReviewSession(s)),
                    ),
            ],
          );
        },
      ),
    );
  }
}

class _OvertimeCard extends StatelessWidget {
  final OvertimeSession session;
  final OvertimeCubit cubit;
  final bool canReview;
  const _OvertimeCard({required this.session, required this.cubit, required this.canReview});

  Color _statusColor() {
    switch (session.status) {
      case OvertimeStatus.approved:
        return Colors.green;
      case OvertimeStatus.rejected:
        return Colors.red;
      case OvertimeStatus.inProgress:
        return Colors.blue;
      default:
        return Colors.orange;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${session.userName} • ${session.hours.toStringAsFixed(1)}h', style: Theme.of(context).textTheme.titleSmall)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: _statusColor().withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
              child: Text(_statusLabel(l, session.status), style: TextStyle(color: _statusColor(), fontSize: 12)),
            ),
          ]),
          const SizedBox(height: 4),
          Text(session.reason),
          Text('${session.startTime} → ${session.endTime ?? "—"}', style: Theme.of(context).textTheme.bodySmall),
          if (session.startSiteName != null) Text('${l.overtimeSite}: ${session.startSiteName}', style: Theme.of(context).textTheme.bodySmall),
          if (canReview) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(children: [
              TextButton(onPressed: () => cubit.approve(session.id), child: Text(l.overtimeApprove)),
              TextButton(onPressed: () => cubit.reject(session.id), child: Text(l.overtimeReject)),
            ]),
          ],
          if (session.reviewNote != null && session.reviewNote!.isNotEmpty)
            Text('${l.overtimeNote}: ${session.reviewNote}', style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }

  String _statusLabel(AppLocalizations l, String s) {
    switch (s) {
      case OvertimeStatus.approved:
        return l.overtimeApproved;
      case OvertimeStatus.rejected:
        return l.overtimeRejected;
      case OvertimeStatus.inProgress:
        return l.overtimeInProgress;
      default:
        return l.overtimePending;
    }
  }
}