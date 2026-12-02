import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tickets/cubit/tickets_cubit.dart';
import 'package:attendance/features/tickets/model/ticket_model.dart';
import 'package:attendance/features/tickets/service/tickets_service.dart';
import 'package:attendance/features/tickets/view/ticket_detail_view.dart';
import 'package:attendance/features/tickets/view/widgets/ticket_status_mark.dart';

/// Employee tickets — report and track, one ledger.
///
/// Identity, priority, status and owner read as scan lines; the report
/// form is grouped, not a giant stack. Same cubit calls, same routing.
class EmployeeTicketsView extends StatefulWidget {
  final UserModel user;

  const EmployeeTicketsView({super.key, required this.user});

  @override
  State<EmployeeTicketsView> createState() => _EmployeeTicketsViewState();
}

class _EmployeeTicketsViewState extends State<EmployeeTicketsView> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  String _selectedCategory = 'Hardware';
  String _selectedPriority = 'Medium';
  bool _isFormExpanded = false;

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _resetForm() {
    _formKey.currentState?.reset();
    _titleController.clear();
    _descriptionController.clear();
    _selectedCategory = 'Hardware';
    _selectedPriority = 'Medium';
    setState(() => _isFormExpanded = false);
  }

  void _submitForm(BuildContext context) {
    if (_formKey.currentState!.validate()) {
      context.read<TicketsCubit>().createTicket(
        title: _titleController.text,
        description: _descriptionController.text,
        category: _selectedCategory,
        priority: _selectedPriority,
      );
      _resetForm();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => TicketsCubit(
        ticketsService: TicketsService(),
        currentUser: widget.user,
      ),
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          title: const Text('Support Tickets'),
          actions: [
            Builder(
              builder: (context) => IconButton(
                tooltip: 'Refresh tickets',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () => context.read<TicketsCubit>().refreshTickets(),
              ),
            ),
          ],
        ),
        body: BlocListener<TicketsCubit, TicketsState>(
          listener: (context, state) {
            if (state.errorMessage != null) {
              showAppSnack(
                context,
                state.errorMessage!,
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
          child: BlocBuilder<TicketsCubit, TicketsState>(
            builder: (context, state) {
              final cubit = context.read<TicketsCubit>();
              final visibleTickets = state.getVisibleTickets(false);
              final stats = state.getEmployeeStatistics();

              return ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                children: [
                  _DeskMasthead(
                    total: stats.total,
                    pending: stats.pending,
                    completed: stats.completed,
                    onToggleForm: () =>
                        setState(() => _isFormExpanded = !_isFormExpanded),
                    isFormExpanded: _isFormExpanded,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (_isFormExpanded) _buildReportForm(context),
                  if (_isFormExpanded) const SizedBox(height: AppSpacing.md),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final status in const [
                          'All',
                          'Pending',
                          'In Progress',
                          'Resolved',
                          'Closed',
                        ])
                          Padding(
                            padding: const EdgeInsets.only(
                              right: AppSpacing.sm,
                            ),
                            child: FilterChip(
                              label: Text(status),
                              selected: state.selectedStatusFilter == status,
                              onSelected: (_) =>
                                  cubit.updateStatusFilter(status),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (visibleTickets.isEmpty)
                    AppEmptyState(
                      icon: Icons.inbox_outlined,
                      title: 'No issues reported yet',
                      hint:
                          'Open the form above to send your first support request.',
                    )
                  else
                    ...visibleTickets.map(
                      (ticket) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: _TicketRow(
                          ticket: ticket,
                          onTap: () {
                            cubit.selectTicket(ticket);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => TicketDetailView(
                                  ticket: ticket,
                                  user: widget.user,
                                  cubit: cubit,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildReportForm(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Report a new issue', style: text.titleLarge),
            const SizedBox(height: AppSpacing.lg),
            Text('Issue', style: text.labelMedium),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _titleController,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Issue title'),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Title is required';
                }
                if (value.trim().length < 5) {
                  return 'Title must be at least 5 characters';
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _descriptionController,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Description'),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Description is required';
                }
                if (value.trim().length < 10) {
                  return 'Description must be at least 10 characters';
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Classification', style: text.labelMedium),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedCategory,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: TicketConstants.categories
                        .map(
                          (cat) =>
                              DropdownMenuItem(value: cat, child: Text(cat)),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedCategory = value);
                      }
                    },
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedPriority,
                    decoration: const InputDecoration(labelText: 'Priority'),
                    items: TicketConstants.priorities
                        .map(
                          (priority) => DropdownMenuItem(
                            value: priority,
                            child: Text(priority),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedPriority = value);
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: () => _submitForm(context),
              child: const Text('Submit ticket'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeskMasthead extends StatelessWidget {
  final int total;
  final int pending;
  final int completed;
  final bool isFormExpanded;
  final VoidCallback onToggleForm;

  const _DeskMasthead({
    required this.total,
    required this.pending,
    required this.completed,
    required this.isFormExpanded,
    required this.onToggleForm,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('SUPPORT', style: text.labelMedium),
        const SizedBox(height: AppSpacing.xs),
        Text('Support desk', style: text.headlineSmall),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '$total total  •  $pending open  •  $completed completed',
          style: AppType.numeric(
            text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton.tonalIcon(
          onPressed: onToggleForm,
          icon: Icon(isFormExpanded ? Icons.close_rounded : Icons.add_rounded),
          label: Text(isFormExpanded ? 'Hide form' : 'Report new issue'),
        ),
      ],
    );
  }
}

/// Dense ticket row — identity, marks, owner line.
class _TicketRow extends StatelessWidget {
  final TicketModel ticket;
  final VoidCallback onTap;

  const _TicketRow({required this.ticket, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: scheme.outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(ticket.title, style: text.titleMedium)),
                  const SizedBox(width: AppSpacing.sm),
                  TicketStatusMark(status: ticket.status),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${ticket.ticketNumber}  •  ${ticket.category}  •  ${ticket.priority}',
                style: AppType.numeric(
                  text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              if (ticket.isAssigned) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Assigned to ${ticket.assignedToItMemberName}',
                  style: text.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
