import 'dart:async';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/reports/export/report_export_service.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';
import 'package:attendance/features/attendance/reports/service/reports_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';

part 'reports_state.dart';

/// Cubit for daily/weekly/monthly attendance reports.
///
/// One-shot loads only (no listeners): the viewer picks a period and an
/// optional reference date, the cubit fetches once and emits. Scope is
/// forced per role before every fetch (admin: as requested; manager: own
/// department; employee: self) — Firestore rules enforce the same.
/// Follows existing cubit conventions (copyWith, timer auto-dismiss).
class ReportsCubit extends Cubit<ReportsState> {
  final ReportsService reportsService;
  final ReportExportService exportService;
  final UserModel currentUser;

  Timer? _messageTimer;

  ReportsCubit({
    required this.reportsService,
    required this.currentUser,
    ReportExportService? exportService,
  }) : exportService = exportService ?? ReportExportService(),
       super(ReportsState.initialWeek());

  /// Load the report for the current [ReportsState.period] and
  /// [ReportsState.referenceDate]. Optional [userId]/[department] narrow
  /// the report where the viewer's role allows (see resolveScope).
  Future<void> loadReport({String? userId, String? department}) async {
    try {
      emit(state.copyWith(status: ReportsStatus.loading, errorMessage: null));
      final report = await _fetch(userId: userId, department: department);
      if (!isClosed) {
        // Per-site filter (item 11): the selected site name may not exist
        // in the newly loaded period (e.g. switching week → month → a
        // different week). Keeping a stale filter silently blanked the
        // report and made period switching look broken (owner bug
        // 2026-11-16), so it is dropped here when the site no longer
        // appears in the report, and preserved when it still does.
        final filter = state.siteFilter;
        final stillValid =
            filter == null ||
            filter.isEmpty ||
            report.details.any(
              (d) => d.checkInSiteName == filter || d.checkOutSiteName == filter,
            );
        emit(
          state.copyWith(
            status: ReportsStatus.success,
            report: report,
            siteFilter: stillValid ? filter : null,
            clearSiteFilter: !stillValid,
            errorMessage: null,
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 2));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: ReportsStatus.error,
            errorMessage: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  /// Dispatch to the service method matching the selected period. Each
  /// one resolves the same scope and runs the same bounded query.
  Future<AttendanceReport> _fetch({
    String? userId,
    String? department,
  }) {
    return switch (state.period) {
      ReportPeriod.day => reportsService.getDailyReport(
        requester: currentUser,
        userId: userId,
        department: department,
        referenceDate: state.referenceDate,
      ),
      ReportPeriod.week => reportsService.getWeeklyReport(
        requester: currentUser,
        userId: userId,
        department: department,
        referenceDate: state.referenceDate,
      ),
      ReportPeriod.month => reportsService.getMonthlyReport(
        requester: currentUser,
        userId: userId,
        department: department,
        referenceDate: state.referenceDate,
      ),
    };
  }

  /// Switch week/month and reload with the same reference date.
  Future<void> setPeriod(ReportPeriod period) async {
    if (isClosed || state.period == period) return;
    emit(state.copyWith(period: period));
    await loadReport();
  }

  /// Move to the previous period and reload.
  Future<void> previousPeriod() async {
    if (isClosed) return;
    emit(state.copyWith(referenceDate: _shift(state.referenceDate, -1)));
    await loadReport();
  }

  /// Move to the next period and reload.
  Future<void> nextPeriod() async {
    if (isClosed) return;
    emit(state.copyWith(referenceDate: _shift(state.referenceDate, 1)));
    await loadReport();
  }

  /// Jump back to the current period and reload.
  Future<void> currentPeriod() async {
    if (isClosed) return;
    emit(state.copyWith(referenceDate: DateTime.now()));
    await loadReport();
  }

  DateTime _shift(DateTime date, int direction) {
    if (state.period == ReportPeriod.day) {
      return date.add(Duration(days: direction));
    }
    if (state.period == ReportPeriod.week) {
      return date.add(Duration(days: 7 * direction));
    }
    return DateTime(date.year, date.month + direction, 1);
  }

  /// Generate the `.xlsx` for the report currently on screen and hand it
  /// to the platform share sheet.
  ///
  /// Uses the already-loaded report — no second query — so the workbook
  /// can never contain rows the screen was not allowed to show, and no
  /// Firestore write happens anywhere on this path.
  ///
  /// Re-entrant taps are ignored while an export is running, so a
  /// double-tap cannot produce two share sheets.
  ///
  /// Role gate (approved 2026-11-05): only admins/managers may export;
  /// the employee's own report stays viewable but never leaves as a
  /// transferable workbook. The button is already hidden for employees;
  /// this closes the round-trip for any stale/hidden entry point.
  Future<void> exportExcel({bool rightToLeft = false}) async {
    if (isClosed || state.isExporting) return;
    if (!(currentUser.isAdmin || currentUser.isManager)) return;
    final report = state.filteredReport ?? state.report;
    if (report == null) return;

    emit(
      state.copyWith(
        isExporting: true,
        exportFileName: null,
        exportError: null,
      ),
    );
    try {
      final result = await exportService.export(
        report: report,
        rightToLeft: rightToLeft,
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            isExporting: false,
            exportFileName: result.fileName,
            exportError: null,
          ),
        );
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            isExporting: false,
            exportFileName: null,
            exportError: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  /// Per-site filter (item 11). Re-runs nothing — the workbook and the
  /// on-screen report both recompute from the already-loaded report.
  void setSiteFilter(String? site) {
    if (isClosed) return;
    emit(state.copyWith(siteFilter: site, clearSiteFilter: site == null));
  }
  /// dismissing the "exported X" note never also resets the report.
  void clearExportFeedback() {
    if (isClosed) return;
    emit(state.copyWith(exportFileName: null, exportError: null));
  }

  /// Clear error and success messages
  void clearMessages() {
    _messageTimer?.cancel();
    if (!isClosed) {
      emit(
        state.copyWith(
          status: ReportsStatus.initial,
          errorMessage: null,
          successMessage: null,
        ),
      );
    }
  }

  /// Clear messages after a delay (auto-dismiss)
  void _clearMessagesAfterDelay(Duration delay) {
    _messageTimer?.cancel();
    _messageTimer = Timer(delay, clearMessages);
  }

  /// Cleanup resources. Idempotent: safe to call more than once
  /// (e.g. test teardown plus provider disposal).
  @override
  Future<void> close() async {
    if (isClosed) return;
    _messageTimer?.cancel();
    _messageTimer = null;
    return super.close();
  }
}
