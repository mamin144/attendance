import 'package:attendance/core/config/constants.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// Small, dependency-free label mappers.
///
/// Stored values (roles, attendance statuses, ticket statuses) stay in English
/// in Firestore and in filter state; only what the user *sees* is translated.
extension L10nLabels on AppLocalizations {
  /// Human label for a stored role value (`admin`, `ceo`, `hr`, ...).
  ///
  /// Unknown values fall back to the capitalized raw value so a newly added
  /// role still renders something sensible instead of disappearing.
  String roleDisplay(String role) {
    switch (role) {
      case UserRole.admin:
        return roleAdmin;
      case UserRole.ceo:
        return roleCeo;
      case UserRole.hr:
        return roleHr;
      case UserRole.manager:
        return roleManager;
      case UserRole.employee:
        return roleEmployee;
      default:
        return role.isEmpty
            ? roleEmployee
            : role[0].toUpperCase() + role.substring(1);
    }
  }

  /// Human label for a stored attendance status (`present`/`absent`/`late`).
  String attendanceStatusLabel(String status) {
    switch (status) {
      case 'present':
        return statusPresent;
      case 'late':
        return statusLate;
      case 'absent':
        return statusAbsent;
      default:
        return status;
    }
  }

  /// Human label for a stored ticket status (`pending`, `in_progress`, ...).
  String ticketStatusLabel(String status) {
    switch (status) {
      case 'pending':
        return ticketsStatusPending;
      case 'in_progress':
        return ticketsStatusInProgress;
      case 'resolved':
        return ticketsStatusResolved;
      case 'closed':
        return ticketsStatusClosed;
      default:
        return status;
    }
  }
}
