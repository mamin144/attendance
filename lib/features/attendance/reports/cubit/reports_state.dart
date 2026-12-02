part of 'reports_cubit.dart';

/// Status enum for report operations.
enum ReportsStatus {
  initial, // Initial state
  loading, // Fetching report
  success, // Report loaded
  error, // Error occurred
}

/// State for attendance reports.
class ReportsState extends Equatable {
  final ReportsStatus status;
  final ReportPeriod period;
  final DateTime referenceDate; // Any date inside the viewed period
  final AttendanceReport? report;
  final String? errorMessage;
  final String? successMessage;

  /// Per-site filter (item 11). Null / 'all' = every site in the
  /// loaded report. Stored as the site NAME (matching the detail's
  /// check-in/check-out site name), never a Firestore id, so the
  /// filter survives a reload unchanged.
  final String? siteFilter;

  /// True while a workbook is being generated and shared. Kept separate
  /// from [status] so an export never blanks or reloads the report the
  /// user is looking at.
  final bool isExporting;

  /// Filename of the workbook that was just shared.
  final String? exportFileName;

  /// Set when the export failed; already a user-facing message.
  final String? exportError;

  const ReportsState({
    this.status = ReportsStatus.initial,
    required this.period,
    required this.referenceDate,
    this.report,
    this.errorMessage,
    this.successMessage,
    this.siteFilter,
    this.isExporting = false,
    this.exportFileName,
    this.exportError,
  });

  factory ReportsState.initialWeek() => ReportsState(
    status: ReportsStatus.initial,
    period: ReportPeriod.week,
    referenceDate: DateTime.now(),
  );

  /// The covered range for the current period/reference.
  ReportRange get range => switch (period) {
    ReportPeriod.day => ReportRange.dayOf(referenceDate),
    ReportPeriod.week => ReportRange.weekOf(referenceDate),
    ReportPeriod.month => ReportRange.monthOf(referenceDate),
  };

  /// Whether the report is loading.
  bool get isLoading => status == ReportsStatus.loading;

  /// Export is only offered once a report is on screen: the workbook is
  /// built from that report, never from a second query.
  bool get canExport => filteredReport != null && !isExporting;

  /// Distinct site names present in the loaded report (item 11), for the
  /// per-site filter dropdown. Sorted for stable display.
  List<String> get availableSites {
    final r = report;
    if (r == null) return const [];
    final names = <String>{};
    for (final d in r.details) {
      if (d.checkInSiteName != null && d.checkInSiteName!.isNotEmpty) {
        names.add(d.checkInSiteName!);
      }
      if (d.checkOutSiteName != null && d.checkOutSiteName!.isNotEmpty) {
        names.add(d.checkOutSiteName!);
      }
    }
    final list = names.toList()..sort();
    return list;
  }

  /// The report actually shown/exported: the loaded report filtered to the
  /// selected site (item 11), or the whole report when no site is chosen.
  /// Summary is recomputed so KPIs match the filtered rows exactly.
  AttendanceReport? get filteredReport {
    final r = report;
    if (r == null) return null;
    final site = siteFilter;
    if (site == null || site.isEmpty || site == 'all') return r;
    final filtered = r.details
        .where(
          (d) => d.checkInSiteName == site || d.checkOutSiteName == site,
        )
        .toList();
    var present = 0;
    var late = 0;
    var totalMinutes = 0;
    final users = <String>{};
    for (final d in filtered) {
      users.add(d.userId);
      if (d.isDuplicateDay) continue;
      if (d.status == 'present') present++;
      if (d.status == 'late') late++;
      if (d.durationMinutes != null) totalMinutes += d.durationMinutes!;
    }
    return AttendanceReport(
      range: r.range,
      summary: ReportSummary(
        recordCount: filtered.length,
        present: present,
        late: late,
        totalMinutes: totalMinutes,
        distinctUsers: users.length,
      ),
      details: filtered,
      queryTruncated: r.queryTruncated,
    );
  }

  ReportsState copyWith({
    ReportsStatus? status,
    ReportPeriod? period,
    DateTime? referenceDate,
    AttendanceReport? report,
    String? errorMessage,
    String? successMessage,
    String? siteFilter,
    bool clearSiteFilter = false,
    bool? isExporting,
    String? exportFileName,
    String? exportError,
  }) {
    return ReportsState(
      status: status ?? this.status,
      period: period ?? this.period,
      referenceDate: referenceDate ?? this.referenceDate,
      report: report ?? this.report,
      errorMessage: errorMessage,
      successMessage: successMessage,
      siteFilter: clearSiteFilter ? null : (siteFilter ?? this.siteFilter),
      isExporting: isExporting ?? this.isExporting,
      // Messages intentionally NOT preserved with ?? so that passing
      // null clears them (project convention).
      exportFileName: exportFileName,
      exportError: exportError,
    );
  }

  @override
  List<Object?> get props => [
    status,
    period,
    referenceDate,
    report,
    errorMessage,
    successMessage,
    siteFilter,
    isExporting,
    exportFileName,
    exportError,
  ];
}
