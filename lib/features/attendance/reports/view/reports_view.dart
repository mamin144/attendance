import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
// Only DateFormat is needed from intl. Importing it unscoped would shadow
// Flutter's TextDirection with intl's own class of the same name.
import 'package:intl/intl.dart' show DateFormat;
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/metric.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/attendance/reports/cubit/reports_cubit.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';
import 'package:attendance/features/attendance/reports/service/reports_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:attendance/l10n/l10n_ext.dart';

/// Weekly/monthly attendance reports — dense, scan-friendly ledger.
///
/// Period toggle + previous/today/next navigation, KPI strip, and a
/// ledger. Export is admin/manager only (approved 2026-11-05): the
/// button is hidden for employees AND the cubit re-checks the role,
/// so a stale/hidden entry point can never produce a workbook.
/// detailed log with site snapshots and restrained review marks.
/// One-shot loads only (no listeners). Scope is forced per role inside
/// the cubit: employees see only themselves, managers their department.
class ReportsView extends StatelessWidget {
  final UserModel user;
  final ReportsCubit? reportsCubit;

  const ReportsView({super.key, required this.user, this.reportsCubit});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          reportsCubit ??
                ReportsCubit(
                  reportsService: ReportsService(),
                  currentUser: user,
                )
            ..loadReport(),
      child: _ReportsBody(user: user),
    );
  }
}

class _ReportsBody extends StatelessWidget {
  final UserModel user;
  const _ReportsBody({required this.user});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l.reportsTitle)),
      body: BlocListener<ReportsCubit, ReportsState>(
        listener: (context, state) {
          if (state.errorMessage != null) {
            showAppSnack(
              context,
              state.errorMessage!,
              kind: AppSnackKind.error,
            );
            context.read<ReportsCubit>().clearMessages();
          }
          final exported = state.exportFileName;
          if (exported != null) {
            showAppSnack(
              context,
              l.exportComplete(exported),
              kind: AppSnackKind.success,
            );
            context.read<ReportsCubit>().clearExportFeedback();
          }
          final exportError = state.exportError;
          if (exportError != null) {
            showAppSnack(context, exportError, kind: AppSnackKind.error);
            context.read<ReportsCubit>().clearExportFeedback();
          }
        },
        child: BlocBuilder<ReportsCubit, ReportsState>(
          builder: (context, state) {
            return RefreshIndicator(
              onRefresh: () => context.read<ReportsCubit>().loadReport(),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildPeriodBar(context, state),
                        const SizedBox(height: AppSpacing.md),
                        if (state.isLoading)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.all(AppSpacing.xxxl),
                              child: CircularProgressIndicator(),
                            ),
                          )
                        else if (state.report == null)
                          AppEmptyState(
                            icon: Icons.assessment_outlined,
                            title: l.reportsNoReportYet,
                            hint: l.reportsNoReportHint,
                          )
                        else if (state.report!.details.isEmpty)
                          AppEmptyState(
                            icon: Icons.event_busy_outlined,
                            title: l.reportsNoAttendanceInPeriod,
                            hint: l.reportsNoAttendanceHint,
                          )
                        else if (state.filteredReport!.details.isEmpty)
                          AppEmptyState(
                            icon: Icons.place_outlined,
                            title: l.reportsNoSiteRecords,
                            hint: l.reportsNoSiteRecordsHint,
                          )
                        else ...[
                          _buildSummary(context, state.filteredReport!.summary),
                          if (state.filteredReport!.queryTruncated) ...[
                            const SizedBox(height: AppSpacing.md),
                            const _TruncationNotice(),
                          ],
                          const SizedBox(height: AppSpacing.lg),
                          _buildDetails(context, state.filteredReport!),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildPeriodBar(BuildContext context, ReportsState state) {
    final cubit = context.read<ReportsCubit>();
    final l = AppLocalizations.of(context)!;
    return Column(
      children: [
        SegmentedButton<ReportPeriod>(
          segments: [
            ButtonSegment(
              value: ReportPeriod.day,
              icon: const Icon(Icons.today_outlined),
              label: Text(l.reportDay),
            ),
            ButtonSegment(
              value: ReportPeriod.week,
              icon: const Icon(Icons.calendar_view_week_outlined),
              label: Text(l.reportWeek),
            ),
            ButtonSegment(
              value: ReportPeriod.month,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(l.reportMonth),
            ),
          ],
          selected: {state.period},
          onSelectionChanged: (selection) => cubit.setPeriod(selection.first),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left_rounded),
              tooltip: l.reportsPreviousPeriod,
              onPressed: () => cubit.previousPeriod(),
            ),
            Expanded(
              child: Text(
                state.range.label,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right_rounded),
              tooltip: l.reportNextPeriod,
              onPressed: () => cubit.nextPeriod(),
            ),
            TextButton(
              onPressed: () => cubit.currentPeriod(),
              child: Text(l.reportToday),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _buildSiteFilter(context, state),
        const SizedBox(height: AppSpacing.sm),
        _buildExportButton(context, state),
      ],
    );
  }

  /// Per-site filter (item 11). Hidden until a report is loaded; the
  /// dropdown lists every site name that appears in the report, plus an
  /// "all sites" entry. Filtering is in-memory, so changing it never
  /// re-queries Firestore.
  Widget _buildSiteFilter(BuildContext context, ReportsState state) {
    if (state.report == null || state.availableSites.isEmpty) {
      return const SizedBox.shrink();
    }
    final l = AppLocalizations.of(context)!;
    final cubit = context.read<ReportsCubit>();
    // Keyed by the current filter so the FormField re-seeds when the
    // filter changes outside the dropdown (e.g. loadReport drops a
    // filter that no longer exists in the newly loaded period).
    return DropdownButtonFormField<String>(
      key: ValueKey('report-site-filter-${state.siteFilter ?? 'all'}'),
      initialValue: state.siteFilter ?? 'all',
      decoration: InputDecoration(
        labelText: l.reportSiteFilter,
        prefixIcon: const Icon(Icons.place_outlined),
      ),
      items: [
        DropdownMenuItem(value: 'all', child: Text(l.reportAllSites)),
        for (final site in state.availableSites)
          DropdownMenuItem(value: site, child: Text(site)),
      ],
      onChanged: (v) => cubit.setSiteFilter(v == 'all' ? null : v),
    );
  }

  /// Export affordance. Hidden for employees (approved 2026-11-05:
  /// own-report viewers never get an export path), disabled until a
  /// report is on screen and while an export is running, so repeated
  /// taps cannot stack share sheets.
  Widget _buildExportButton(BuildContext context, ReportsState state) {
    if (!(user.isAdmin || user.isManager)) return const SizedBox.shrink();
    final l = AppLocalizations.of(context)!;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        FilledButton.tonalIcon(
          onPressed: state.canExport
              ? () => _export(context, state)
              : null,
          icon: state.isExporting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.table_view_outlined),
          label: Text(state.isExporting ? l.exporting : l.exportExcel),
        ),
      ],
    );
  }

  /// Runs the export. A truncated report gets an explicit confirmation
  /// first, so the user is told the file may be incomplete BEFORE a file
  /// leaves their hands rather than only finding out afterwards.
  Future<void> _export(BuildContext context, ReportsState state) async {
    final report = state.report;
    if (report == null) return;
    final l = AppLocalizations.of(context)!;

    if (report.queryTruncated) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l.reportsExportIncompleteTitle),
          content: Text(
            l.reportsExportIncompleteBody(
              state.range.label.toLowerCase(),
              '${ReportsService.reportPageLimit}',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l.reportsExportAnyway),
            ),
          ],
        ),
      );
      if (proceed != true || !context.mounted) return;
    }

    if (!context.mounted) return;
    await context.read<ReportsCubit>().exportExcel(
      // Arabic users get a right-to-left sheet; the physical column order
      // is unchanged either way.
      rightToLeft: Directionality.of(context) == TextDirection.rtl,
    );
  }

  /// One ledger strip instead of three cards — numbers carry the weight.
  Widget _buildSummary(BuildContext context, ReportSummary summary) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Metric(
              value: '${summary.present}',
              caption: l.reportsPresent,
              accent: true,
            ),
          ),
          Container(width: 0.8, height: 44, color: scheme.outline),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.lg),
              child: Metric(value: '${summary.late}', caption: l.reportsLate),
            ),
          ),
          Container(width: 0.8, height: 44, color: scheme.outline),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.lg),
              child: Metric(
                value: summary.totalHoursDisplay,
                caption: l.reportsHours,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetails(BuildContext context, AttendanceReport report) {
    final l = AppLocalizations.of(context)!;
    if (report.details.isEmpty) {
      return AppEmptyState(
        icon: Icons.event_busy_outlined,
        title: l.reportsNoAttendanceInPeriod,
        hint: l.reportsNoAttendanceHint,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.reportsDetailsCount('${report.details.length}'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpacing.sm),
        ...report.details.map(
          (detail) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: _DetailRow(detail: detail),
          ),
        ),
      ],
    );
  }
}

/// Restrained inline notice shown when the source query hit the record
/// page limit — states the possible incompleteness plainly instead of
/// presenting a cut-short report as complete.
class _TruncationNotice extends StatelessWidget {
  const _TruncationNotice();

  @override
  Widget build(BuildContext context) {
    final status = AppStatusColors.of(context);
    final l = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: status.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: status.warning.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: status.warning, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              l.reportsLimitNotice('${ReportsService.reportPageLimit}'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: status.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Scan-friendly ledger row — date, status marks, times, site, flag.
class _DetailRow extends StatelessWidget {
  final ReportDetail detail;

  const _DetailRow({required this.detail});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final status = AppStatusColors.of(context);
    final l = AppLocalizations.of(context)!;
    final checkIn = detail.checkIn == null
        ? '--:--'
        : DateFormat('hh:mm a').format(detail.checkIn!);
    final checkOut = detail.checkOut == null
        ? '--:--'
        : DateFormat('hh:mm a').format(detail.checkOut!);
    final duration = detail.durationMinutes == null
        ? '—'
        : _formatMinutes(l, detail.durationMinutes!);
    final siteLine = [
      if (detail.checkInSiteName != null)
        l.attendanceSiteIn(detail.checkInSiteName!),
      if (detail.checkOutSiteName != null)
        l.attendanceSiteOut(detail.checkOutSiteName!),
    ].join('   ');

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
              Expanded(
                child: Text(
                  '${DateFormat('EEE, MMM d').format(detail.date)}'
                  '${detail.userName.isEmpty ? '' : ' • ${detail.userName}'}',
                  style: text.titleMedium,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              StatusBadge.info(l.attendanceStatusLabel(detail.status)),
              if (detail.reviewFlag) ...[
                const SizedBox(width: AppSpacing.xs),
                StatusBadge.warning(l.reportsReview),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            l.reportsDetailTimes(checkIn, checkOut, duration),
            style: AppType.numeric(
              text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          if (siteLine.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              siteLine,
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          // Review indicator only: restrained mark + reason, never a
          // blocking alert, never gating attendance.
          if (detail.reviewFlag && detail.flagReason != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              detail.flagReason!,
              style: text.bodySmall?.copyWith(
                color: status.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatMinutes(AppLocalizations l, int minutes) {
    if (minutes < 60) return l.reportsDurationMinutes('$minutes');
    return l.reportsDurationHours(
      '${minutes ~/ 60}',
      '${minutes % 60}',
    );
  }
}
