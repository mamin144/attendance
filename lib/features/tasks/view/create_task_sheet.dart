import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tasks/service/tasks_service.dart';
import 'package:attendance/core/widgets/app_feedback.dart';

class CreateTaskResult {
  final UserModel assignedTo;
  final String title;
  final String description;
  final DateTime? dueAt;

  CreateTaskResult({
    required this.assignedTo,
    required this.title,
    required this.description,
    required this.dueAt,
  });
}

class CreateTaskSheet extends StatefulWidget {
  final UserModel requester;

  const CreateTaskSheet({super.key, required this.requester});

  @override
  State<CreateTaskSheet> createState() => _CreateTaskSheetState();
}

class _CreateTaskSheetState extends State<CreateTaskSheet> {
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final _to = TextEditingController();

  final _service = TasksService();
  UserModel? _selected;
  DateTime? _dueAt;

  void _handleToChange() {
    if (_selected != null) return;
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _to.addListener(_handleToChange);
  }

  @override
  void dispose() {
    _to.removeListener(_handleToChange);
    _title.dispose();
    _desc.dispose();
    _to.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        top: AppSpacing.lg,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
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
          Text('Assign task', style: text.titleLarge),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Set a clear owner, due date, and description so execution stays clean.',
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _title,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _desc,
            maxLines: 3,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _to,
            decoration: InputDecoration(
              labelText: 'Assign to',
              hintText: widget.requester.role == 'manager'
                  ? 'Search within your department'
                  : 'Search employees',
              suffixIcon: _selected == null
                  ? null
                  : IconButton(
                      tooltip: 'Clear selection',
                      onPressed: () {
                        setState(() => _selected = null);
                        _to.clear();
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          StreamBuilder<List<UserModel>>(
            stream: _service.watchAssignableUsers(
              requester: widget.requester,
              query: _to.text,
            ),
            builder: (context, snap) {
              final users = snap.data ?? const [];
              if (_selected != null) {
                return Container(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: scheme.outline),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: scheme.primaryContainer,
                      child: Icon(Icons.person_rounded, color: scheme.primary),
                    ),
                    title: Text(_selected!.name),
                    subtitle: Text(_selected!.department),
                  ),
                );
              }
              if (users.isEmpty) return const SizedBox.shrink();
              return SizedBox(
                height: 220,
                child: Container(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: scheme.outline),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    itemCount: users.length,
                    separatorBuilder: (context, index) => Divider(
                      height: 1,
                      indent: AppSpacing.lg,
                      endIndent: AppSpacing.lg,
                    ),
                    itemBuilder: (context, i) {
                      final u = users[i];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: scheme.primaryContainer,
                          child: Text(
                            u.name.isNotEmpty ? u.name[0].toUpperCase() : 'U',
                            style: text.titleMedium?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        title: Text(u.name),
                        subtitle: Text('${u.department} • ${u.title}'),
                        onTap: () {
                          setState(() => _selected = u);
                          _to.text = u.name;
                        },
                      );
                    },
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365)),
                initialDate: _dueAt ?? DateTime.now(),
              );
              if (picked == null) return;
              setState(() => _dueAt = picked);
            },
            icon: const Icon(Icons.event_rounded),
            label: Text(
              _dueAt == null
                  ? 'Select due date'
                  : 'Due ${DateFormat('MMM d, y').format(_dueAt!)}',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    if (_selected == null) {
                      showAppSnack(
                        context,
                        'Select an assignee',
                        kind: AppSnackKind.error,
                      );
                      return;
                    }
                    final title = _title.text.trim();
                    if (title.isEmpty) {
                      showAppSnack(
                        context,
                        'Title is required',
                        kind: AppSnackKind.error,
                      );
                      return;
                    }
                    Navigator.pop(
                      context,
                      CreateTaskResult(
                        assignedTo: _selected!,
                        title: title,
                        description: _desc.text,
                        dueAt: _dueAt,
                      ),
                    );
                  },
                  child: const Text('Assign'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
