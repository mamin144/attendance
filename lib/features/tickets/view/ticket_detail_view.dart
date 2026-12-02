import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/section_header.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tickets/cubit/tickets_cubit.dart';
import 'package:attendance/features/tickets/model/ticket_model.dart';
import 'package:attendance/features/tickets/view/widgets/ticket_status_mark.dart';

/// Ticket dossier — identity, timeline, ownership, IT actions.
///
/// Same blocks, same actions, same messages; ledger surfaces with
/// shared status marks instead of bespoke chips.
class TicketDetailView extends StatefulWidget {
  final TicketModel ticket;
  final UserModel user;
  final TicketsCubit cubit;

  const TicketDetailView({
    super.key,
    required this.ticket,
    required this.user,
    required this.cubit,
  });

  @override
  State<TicketDetailView> createState() => _TicketDetailViewState();
}

class _TicketDetailViewState extends State<TicketDetailView> {
  late TicketModel _currentTicket;
  final _notesController = TextEditingController();
  String _selectedStatus = '';

  @override
  void initState() {
    super.initState();
    _currentTicket = widget.ticket;
    _selectedStatus = _currentTicket.status;
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canManage = widget.user.isITTeam;
    final canView =
        widget.user.isITTeam ||
        (widget.user.isManager &&
            _currentTicket.reporterDepartment == widget.user.department) ||
        _currentTicket.reporterId == widget.user.uid;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(title: Text(_currentTicket.ticketNumber)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.xxxl,
        ),
        children: [
          _Header(ticket: _currentTicket),
          const SizedBox(height: AppSpacing.lg),
          _InfoBlock(
            title: 'Reporter',
            children: [
              _InfoRow(label: 'Name', value: _currentTicket.reporterName),
              _InfoRow(
                label: 'Department',
                value: _currentTicket.reporterDepartment,
              ),
              _InfoRow(label: 'Ticket ID', value: _currentTicket.id),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          _InfoBlock(
            title: 'Description',
            children: [Text(_currentTicket.description)],
          ),
          const SizedBox(height: AppSpacing.md),
          _InfoBlock(
            title: 'Timeline',
            children: [
              _InfoRow(
                label: 'Created',
                value: DateFormat(
                  'MMM d, y • h:mm a',
                ).format(_currentTicket.createdAt),
              ),
              if (_currentTicket.resolvedAt != null)
                _InfoRow(
                  label: 'Resolved',
                  value: DateFormat(
                    'MMM d, y • h:mm a',
                  ).format(_currentTicket.resolvedAt!),
                ),
            ],
          ),
          if (_currentTicket.isAssigned) ...[
            const SizedBox(height: AppSpacing.md),
            _InfoBlock(
              title: 'Assignment',
              children: [
                _InfoRow(
                  label: 'Owner',
                  value: _currentTicket.assignedToItMemberName ?? 'N/A',
                ),
              ],
            ),
          ],
          if (_currentTicket.itNotes.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            _InfoBlock(
              title: 'IT Notes',
              children: [Text(_currentTicket.itNotes)],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          if (canManage)
            _buildManagement(context)
          else if (canView)
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
              child: Text(
                _currentTicket.isAssigned
                    ? '${_currentTicket.assignedToItMemberName} is handling this issue.'
                    : 'This issue is waiting for assignment.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildManagement(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'IT Actions'),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<String>(
            initialValue: _selectedStatus,
            decoration: const InputDecoration(labelText: 'Update status'),
            items: TicketConstants.statuses
                .map(
                  (status) =>
                      DropdownMenuItem(value: status, child: Text(status)),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => _selectedStatus = value);
            },
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            onPressed: () {
              widget.cubit.updateTicketStatus(
                ticketId: _currentTicket.id,
                newStatus: _selectedStatus,
              );
              showAppSnack(
                context,
                'Status updated to $_selectedStatus',
                kind: AppSnackKind.success,
              );
            },
            child: const Text('Save status'),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!_currentTicket.isAssignedTo(widget.user.uid))
            FilledButton.tonalIcon(
              onPressed: () {
                widget.cubit.assignTicketToMe(_currentTicket.id);
                showAppSnack(
                  context,
                  'Ticket assigned to you',
                  kind: AppSnackKind.success,
                );
              },
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Assign to me'),
            ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: _notesController,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Add IT notes'),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton.tonal(
            onPressed: () {
              if (_notesController.text.trim().isEmpty) return;
              widget.cubit.addITNotes(
                ticketId: _currentTicket.id,
                notes: _notesController.text.trim(),
              );
              _notesController.clear();
              showAppSnack(context, 'Notes saved', kind: AppSnackKind.success);
            },
            child: const Text('Save notes'),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final TicketModel ticket;
  const _Header({required this.ticket});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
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
          Text(ticket.title, style: text.headlineSmall),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              TicketStatusMark(status: ticket.status),
              TicketPriorityMark(priority: ticket.priority),
              StatusBadge.neutral(ticket.category),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoBlock extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _InfoBlock({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
          SectionHeader(title: title),
          const SizedBox(height: AppSpacing.md),
          ...children,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}
