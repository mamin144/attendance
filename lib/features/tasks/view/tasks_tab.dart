import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tasks/cubit/tasks_cubit.dart';
import 'package:attendance/features/tasks/model/task_model.dart';
import 'package:attendance/features/tasks/service/tasks_service.dart';
import 'package:attendance/features/tasks/view/create_task_sheet.dart';

/// Task board — operational ledger, not card soup.
///
/// Priority/status/assignee/deadline read as one scan line; actions stay
/// thumb-reachable. Same cubit calls, same view switching, same FAB flow.
class TasksTab extends StatelessWidget {
  final UserModel user;

  const TasksTab({super.key, required this.user});

  bool get canAssignTasks => user.isAdmin || user.isManager;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => TasksCubit(tasksService: TasksService(), user: user),
      child: BlocConsumer<TasksCubit, TasksState>(
        listener: (context, state) {
          final msg = state.errorMessage;
          if (msg == null) return;
          showAppSnack(context, msg, kind: AppSnackKind.error);
          context.read<TasksCubit>().clearError();
        },
        builder: (context, state) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            floatingActionButton: canAssignTasks
                ? FloatingActionButton.extended(
                    onPressed: () async {
                      final res = await showModalBottomSheet<CreateTaskResult>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => CreateTaskSheet(requester: user),
                      );
                      if (res == null) return;
                      if (!context.mounted) return;
                      context.read<TasksCubit>().createTask(
                        assignedTo: res.assignedTo,
                        title: res.title,
                        description: res.description,
                        dueAt: res.dueAt,
                      );
                    },
                    tooltip: 'Assign task',
                    icon: const Icon(Icons.add_task_rounded),
                    label: const Text('New task'),
                  )
                : null,
            body: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                96,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TasksMasthead(
                    user: user,
                    canAssignTasks: canAssignTasks,
                    view: state.view,
                    count: state.tasks.length,
                    onViewChanged: (v) =>
                        context.read<TasksCubit>().switchView(v),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Expanded(
                    child: state.isLoading
                        ? const Center(child: CircularProgressIndicator())
                        : state.tasks.isEmpty
                        ? AppEmptyState(
                            icon: Icons.task_alt_outlined,
                            title: canAssignTasks
                                ? 'No tasks created yet'
                                : 'No tasks assigned yet',
                            hint: canAssignTasks
                                ? 'Create the first task to start tracking delivery.'
                                : 'New assigned work will appear here.',
                          )
                        : ListView.separated(
                            itemCount: state.tasks.length,
                            separatorBuilder: (context, index) =>
                                const SizedBox(height: AppSpacing.sm),
                            itemBuilder: (context, i) {
                              final t = state.tasks[i];
                              return _TaskRow(
                                task: t,
                                canUpdateStatus: t.assignedToId == user.uid,
                                onStatusChange: (status) => context
                                    .read<TasksCubit>()
                                    .updateStatus(task: t, status: status),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TasksMasthead extends StatelessWidget {
  final UserModel user;
  final bool canAssignTasks;
  final TasksView view;
  final int count;
  final ValueChanged<TasksView> onViewChanged;

  const _TasksMasthead({
    required this.user,
    required this.canAssignTasks,
    required this.view,
    required this.count,
    required this.onViewChanged,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('TASKS', style: text.labelMedium),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(
              child: Text(
                canAssignTasks ? 'Task board' : 'My tasks',
                style: text.headlineSmall,
              ),
            ),
            Text(
              '$count items',
              style: AppType.numeric(
                text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        if (canAssignTasks) ...[
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<TasksView>(
            segments: const [
              ButtonSegment(
                value: TasksView.assignedToMe,
                label: Text('To me'),
                icon: Icon(Icons.person_rounded),
              ),
              ButtonSegment(
                value: TasksView.createdByMe,
                label: Text('Created by me'),
                icon: Icon(Icons.edit_note_rounded),
              ),
            ],
            selected: {view},
            onSelectionChanged: (s) => onViewChanged(s.first),
          ),
        ],
      ],
    );
  }
}

/// Operational task row — status mark, title, one meta line, actions.
class _TaskRow extends StatelessWidget {
  final TaskModel task;
  final bool canUpdateStatus;
  final ValueChanged<String> onStatusChange;

  const _TaskRow({
    required this.task,
    required this.canUpdateStatus,
    required this.onStatusChange,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final due = task.dueAt == null
        ? null
        : DateFormat('MMM d, y').format(task.dueAt!.toDate());
    final meta = [
      'To ${task.assignedToName}',
      task.assignedToDepartment,
      'From ${task.createdByName}',
      if (due != null) 'Due $due',
    ].join('  •  ');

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
              Expanded(child: Text(task.title, style: text.titleMedium)),
              const SizedBox(width: AppSpacing.sm),
              _StatusMark(status: task.status),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            meta,
            style: AppType.numeric(
              text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          if (task.description.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              task.description,
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          if (canUpdateStatus) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                OutlinedButton(
                  onPressed: task.status == 'pending'
                      ? null
                      : () => onStatusChange('pending'),
                  child: const Text('Pending'),
                ),
                OutlinedButton(
                  onPressed: task.status == 'in_progress'
                      ? null
                      : () => onStatusChange('in_progress'),
                  child: const Text('In progress'),
                ),
                FilledButton(
                  onPressed: task.status == 'done'
                      ? null
                      : () => onStatusChange('done'),
                  child: const Text('Done'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Status as icon + text (never color alone).
class _StatusMark extends StatelessWidget {
  final String status;
  const _StatusMark({required this.status});

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case 'done':
        return StatusBadge.success('Done');
      case 'in_progress':
        return StatusBadge.warning('In progress');
      default:
        return StatusBadge.neutral('Pending');
    }
  }
}
