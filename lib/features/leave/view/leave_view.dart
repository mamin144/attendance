import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/leave/cubit/leave_cubit.dart';
import 'package:attendance/features/leave/cubit/leave_state.dart';
import 'package:attendance/features/leave/model/leave_request.dart';
import 'package:attendance/l10n/app_localizations.dart';

class LeaveView extends StatefulWidget {
  final UserModel user;
  const LeaveView({super.key, required this.user});

  @override
  State<LeaveView> createState() => _LeaveViewState();
}

class _LeaveViewState extends State<LeaveView> {
  late final LeaveCubit _cubit;
  final _reasonCtrl = TextEditingController();
  String _type = LeaveType.annual;
  DateTime _start = DateTime.now();
  DateTime _end = DateTime.now().add(const Duration(days: 1));

  @override
  void initState() {
    super.initState();
    _cubit = LeaveCubit(user: widget.user);
    _cubit.load();
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    _cubit.close();
    super.dispose();
  }

  Future<void> _submit() async {
    await _cubit.submit(
      type: _type,
      startDate: _start,
      endDate: _end,
      reason: _reasonCtrl.text.trim(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l.leaveTitle)),
      body: BlocConsumer<LeaveCubit, LeaveState>(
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
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              Text(l.leaveSubmit, style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<String>(
                value: _type,
                decoration: InputDecoration(labelText: l.leaveType),
                items: LeaveType.all
                    .map((t) => DropdownMenuItem(value: t, child: Text(leaveTypeLabel(l, t))))
                    .toList(),
                onChanged: (v) => setState(() => _type = v ?? _type),
              ),
              ListTile(
                title: Text(l.leaveStart),
                subtitle: Text('${_start.year}-${_start.month.toString().padLeft(2, '0')}-${_start.day.toString().padLeft(2, '0')}'),
                trailing: const Icon(Icons.calendar_today),
                onTap: () async {
                  final d = await showDatePicker(context: ctx, initialDate: _start, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)));
                  if (d != null) setState(() => _start = d);
                },
              ),
              ListTile(
                title: Text(l.leaveEnd),
                subtitle: Text('${_end.year}-${_end.month.toString().padLeft(2, '0')}-${_end.day.toString().padLeft(2, '0')}'),
                trailing: const Icon(Icons.calendar_today),
                onTap: () async {
                  final d = await showDatePicker(context: ctx, initialDate: _end, firstDate: _start, lastDate: DateTime.now().add(const Duration(days: 365)));
                  if (d != null) setState(() => _end = d);
                },
              ),
              TextField(controller: _reasonCtrl, decoration: InputDecoration(labelText: l.leaveReason)),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                onPressed: st.status == LeaveUiStatus.submitting ? null : _submit,
                child: Text(st.status == LeaveUiStatus.submitting ? l.leaveSubmitting : l.leaveSubmitAction),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(l.leaveListTitle, style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              if (st.status == LeaveUiStatus.loading)
                const Center(child: CircularProgressIndicator())
              else if (st.items.isEmpty)
                Text(l.leaveEmpty)
              else
                ...st.items.map((r) => _LeaveCard(request: r, cubit: _cubit, canReview: widget.user.canAssignTasks)),
            ],
          );
        },
      ),
    );
  }
}

class _LeaveCard extends StatelessWidget {
  final LeaveRequest request;
  final LeaveCubit cubit;
  final bool canReview;
  const _LeaveCard({required this.request, required this.cubit, required this.canReview});

  Color _statusColor() {
    switch (request.status) {
      case LeaveStatus.approved:
        return Colors.green;
      case LeaveStatus.rejected:
        return Colors.red;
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
            Expanded(child: Text('${request.userName} • ${leaveTypeLabel(l, request.type)} • ${request.days}d', style: Theme.of(context).textTheme.titleSmall)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: _statusColor().withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
              child: Text(_statusLabel(l, request.status), style: TextStyle(color: _statusColor(), fontSize: 12)),
            ),
          ]),
          const SizedBox(height: 4),
          Text(request.reason),
          Text('${request.startDate.toIso8601String().substring(0, 10)} → ${request.endDate.toIso8601String().substring(0, 10)}', style: Theme.of(context).textTheme.bodySmall),
          if (canReview && request.status == LeaveStatus.pending) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(children: [
              TextButton(onPressed: () => cubit.approve(request.id), child: Text(l.leaveApprove)),
              TextButton(onPressed: () => cubit.reject(request.id), child: Text(l.leaveReject)),
            ]),
          ],
          if (request.reviewNote != null && request.reviewNote!.isNotEmpty)
            Text('${l.leaveNote}: ${request.reviewNote}', style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }

  String _statusLabel(AppLocalizations l, String s) {
    switch (s) {
      case LeaveStatus.approved:
        return l.leaveApproved;
      case LeaveStatus.rejected:
        return l.leaveRejected;
      default:
        return l.leavePending;
    }
  }
}

String leaveTypeLabel(AppLocalizations l, String t) {
  switch (t) {
    case LeaveType.annual:
      return l.leaveTypeAnnual;
    case LeaveType.sick:
      return l.leaveTypeSick;
    case LeaveType.unpaid:
      return l.leaveTypeUnpaid;
    default:
      return l.leaveTypeOther;
  }
}

