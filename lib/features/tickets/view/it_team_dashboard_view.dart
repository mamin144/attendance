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

/// IT triage — dense incoming queue with dual filters and fast assignment.
///
/// Same stats, same filters, same assign/takeover/open actions; ledger rows.
class ITTeamDashboardView extends StatelessWidget {
  final UserModel user;

  const ITTeamDashboardView({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          TicketsCubit(ticketsService: TicketsService(), currentUser: user),
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          title: const Text('IT Support Dashboard'),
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
              final stats = state.getItStatistics();
              final visibleTickets = state.getVisibleTickets(user.isITTeam);

              return ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                children: [
                  _ItMasthead(stats: stats),
                  const SizedBox(height: AppSpacing.md),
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
                        const SizedBox(width: AppSpacing.sm),
                        for (final priority in const [
                          'All',
                          'Low',
                          'Medium',
                          'High',
                        ])
                          Padding(
                            padding: const EdgeInsets.only(
                              right: AppSpacing.sm,
                            ),
                            child: FilterChip(
                              label: Text(priority),
                              selected:
                                  state.selectedPriorityFilter == priority,
                              onSelected: (_) =>
                                  cubit.updatePriorityFilter(priority),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (visibleTickets.isEmpty)
                    AppEmptyState(
                      icon: Icons.support_agent_outlined,
                      title: 'No tickets found',
                      hint: 'Incoming support issues will appear here.',
                    )
                  else
                    ...visibleTickets.map(
                      (ticket) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: _ItTicketRow(
                          user: user,
                          ticket: ticket,
                          cubit: cubit,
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
}

class _ItMasthead extends StatelessWidget {
  final ({int total, int pending, int inProgress, int resolved, int unassigned})
  stats;

  const _ItMasthead({required this.stats});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('TRIAGE', style: text.labelMedium),
        const SizedBox(height: AppSpacing.xs),
        Text('IT operations', style: text.headlineSmall),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '${stats.total} total  •  ${stats.pending} pending  •  '
          '${stats.inProgress} active  •  ${stats.unassigned} unassigned',
          style: AppType.numeric(
            text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// Triage row — identity, marks, owner line, fast actions.
class _ItTicketRow extends StatelessWidget {
  final UserModel user;
  final TicketModel ticket;
  final TicketsCubit cubit;

  const _ItTicketRow({
    required this.user,
    required this.ticket,
    required this.cubit,
  });

  void _open(BuildContext context) {
    cubit.selectTicket(ticket);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            TicketDetailView(ticket: ticket, user: user, cubit: cubit),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: () => _open(context),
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
                '${ticket.ticketNumber} • ${ticket.reporterName} • ${ticket.reporterDepartment}',
                style: AppType.numeric(
                  text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  TicketPriorityMark(priority: ticket.priority),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      ticket.isAssigned
                          ? 'Assigned to ${ticket.assignedToItMemberName}'
                          : 'Unassigned',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!ticket.isAssignedTo(user.uid))
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                      ),
                      onPressed: () => cubit.assignTicketToMe(ticket.id),
                      child: Text(
                        ticket.isAssigned ? 'Take over' : 'Assign to me',
                      ),
                    ),
                  TextButton(
                    onPressed: () => _open(context),
                    child: const Text('Open'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
