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
import 'package:attendance/l10n/app_localizations.dart';

/// Manager department tracker — read-only oversight.
///
/// Same stats, filters and routing; ledger rows with shared status marks.
class ManagerDepartmentTrackingView extends StatefulWidget {
  final UserModel user;

  const ManagerDepartmentTrackingView({super.key, required this.user});

  @override
  State<ManagerDepartmentTrackingView> createState() =>
      _ManagerDepartmentTrackingViewState();
}

class _ManagerDepartmentTrackingViewState
    extends State<ManagerDepartmentTrackingView> {
  late final TicketsCubit _cubit;

  @override
  void initState() {
    super.initState();
    _cubit = TicketsCubit(
      ticketsService: TicketsService(),
      currentUser: widget.user,
    );
  }

  @override
  void dispose() {
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => _cubit,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          title: Text(AppLocalizations.of(context)!.ticketsDeptTitle(widget.user.department)),
          actions: [
            Builder(
              builder: (context) => IconButton(
                tooltip: AppLocalizations.of(context)!.ticketsRefresh,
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
          },
          child: BlocBuilder<TicketsCubit, TicketsState>(
            builder: (context, state) {
              final cubit = context.read<TicketsCubit>();
              final stats = state.getDepartmentStatistics();
              final visibleTickets = state.getVisibleTickets(
                false,
                isTracking: true,
              );

              return ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                children: [
                  _DeptMasthead(user: widget.user, stats: stats),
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
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (visibleTickets.isEmpty)
                    AppEmptyState(
                      icon: Icons.track_changes_outlined,
                      title: 'No tickets found',
                      hint:
                          'Tickets from the ${widget.user.department} department will appear here.',
                    )
                  else
                    ...visibleTickets.map(
                      (ticket) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: _ManagerTicketRow(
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
}

class _DeptMasthead extends StatelessWidget {
  final UserModel user;
  final ({int total, int pending, int inProgress, int resolved, int assigned})
  stats;

  const _DeptMasthead({required this.user, required this.stats});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.ticketsDeptLabel, style: text.labelMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(l.ticketsOverview(user.department), style: text.headlineSmall),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '${stats.total} total  •  ${stats.pending} pending  •  '
          '${stats.inProgress} active  •  ${stats.resolved} resolved',
          style: AppType.numeric(
            text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _ManagerTicketRow extends StatelessWidget {
  final TicketModel ticket;
  final VoidCallback onTap;

  const _ManagerTicketRow({required this.ticket, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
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
                ticket.ticketNumber,
                style: AppType.numeric(
                  text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Reported by ${ticket.reporterName}',
                style: text.bodyMedium,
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
                          : ticket.category,
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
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
