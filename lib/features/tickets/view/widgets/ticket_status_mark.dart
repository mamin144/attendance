import 'package:flutter/material.dart';
import 'package:attendance/core/widgets/status_badge.dart';

/// Ticket status as icon + text (never color alone).
///
/// Single mapping shared by every tickets surface (employee, IT,
/// manager, detail) so one status always looks the same everywhere.
class TicketStatusMark extends StatelessWidget {
  final String status;

  const TicketStatusMark({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    return switch (status) {
      'Pending' => StatusBadge.warning(status),
      'In Progress' => StatusBadge.info(status),
      'Resolved' => StatusBadge.success(status),
      'Closed' => StatusBadge.neutral(status),
      _ => StatusBadge.neutral(status),
    };
  }
}

/// Ticket priority mark — text-forward, icon-coded.
class TicketPriorityMark extends StatelessWidget {
  final String priority;

  const TicketPriorityMark({super.key, required this.priority});

  @override
  Widget build(BuildContext context) {
    return switch (priority) {
      'High' || 'Urgent' => StatusBadge.danger(priority),
      'Medium' => StatusBadge.warning(priority),
      _ => StatusBadge.neutral(priority),
    };
  }
}
