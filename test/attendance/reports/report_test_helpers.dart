import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/reports/export/report_export_gateway.dart';
import 'package:attendance/features/attendance/reports/model/report_builder.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';
import 'package:attendance/features/attendance/reports/service/reports_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';

/// Shared builders for report tests (no Firebase involved).
AttendanceRecord testRecord({
  String id = 'r1',
  String userId = 'u1',
  String userName = 'User',
  String department = 'Sales',
  DateTime? date,
  DateTime? checkIn,
  DateTime? checkOut,
  GeoPoint? checkInLocation,
  GeoPoint? checkOutLocation,
  String status = 'present',
  String? checkInSiteName,
  String? checkOutSiteName,
}) {
  final day = date ?? DateTime(2026, 3, 4);
  return AttendanceRecord(
    id: id,
    userId: userId,
    userName: userName,
    department: department,
    date: DateTime(day.year, day.month, day.day),
    checkInTime: checkIn,
    checkOutTime: checkOut,
    checkInLocation: checkInLocation,
    checkOutLocation: checkOutLocation,
    checkInSiteName: checkInSiteName,
    checkOutSiteName: checkOutSiteName,
    status: status,
    createdAt: day,
  );
}

/// In-memory export gateway: records what it was asked to save and can be
/// made to fail, so the export flow is exercised without any platform
/// channel (`path_provider` / `share_plus` do not exist under
/// `flutter test`).
class FakeExportGateway implements ReportExportGateway {
  FakeExportGateway({
    this.failWith,
    this.savedPath = '/fake/reports',
    this.holdSaves = false,
  });

  final Object? failWith;
  final String savedPath;

  /// When true, saves block until [releaseSave] so a second tap can be
  /// attempted while the first is still in flight.
  final bool holdSaves;
  Completer<void>? _saveGate;

  final List<String> savedNames = [];
  final List<List<int>> savedBytes = [];
  int calls = 0;

  void holdSave() {
    _saveGate = Completer<void>();
  }

  void releaseSave() {
    _saveGate?.complete();
    _saveGate = null;
  }

  @override
  Future<String> saveAndShare({
    required String fileName,
    required List<int> bytes,
    String? subject,
  }) async {
    calls++;
    if (_saveGate != null) await _saveGate!.future;
    if (failWith != null) throw failWith!;
    savedNames.add(fileName);
    savedBytes.add(bytes);
    return '$savedPath/$fileName';
  }
}

/// In-memory reports backend: resolves the REAL production scope gate,
/// filters the seed in memory by scope + range, and aggregates with the
/// REAL production builder. Only Firestore transport is faked.
class FakeReportsService extends ReportsService {
  FakeReportsService({
    List<AttendanceRecord>? seed,
    this.failWith,
    this.holdLoads = false,
    this.forceTruncated = false,
  }) : _seed = List.of(seed ?? []),
       super();

  final List<AttendanceRecord> _seed;
  final Exception? failWith;

  /// Simulates a fetch that hit the production record page limit
  /// (reports_service.dart caps every query; a full page = possibly
  /// incomplete report → queryTruncated).
  final bool forceTruncated;

  /// When true, loads wait on [release] (loading-state tests).
  final bool holdLoads;
  Completer<void>? _gate;

  /// Last observed call arguments (scope verification).
  ReportScope? lastScope;
  ReportPeriod? lastPeriod;
  DateTime? lastReference;

  void hold() {
    _gate = Completer<void>();
  }

  void release() {
    _gate?.complete();
    _gate = null;
  }

  Future<AttendanceReport> _load({
    required UserModel requester,
    String? userId,
    String? department,
    DateTime? referenceDate,
    required ReportPeriod period,
  }) async {
    final scope = ReportsService.resolveScope(
      requester: requester,
      userId: userId,
      department: department,
    );
    lastScope = scope;
    lastPeriod = period;
    lastReference = referenceDate;
    if (failWith != null) throw failWith!;
    if (_gate != null) await _gate!.future;
    final reference = referenceDate ?? DateTime.now();
    final range = switch (period) {
      ReportPeriod.day => ReportRange.dayOf(reference),
      ReportPeriod.week => ReportRange.weekOf(reference),
      ReportPeriod.month => ReportRange.monthOf(reference),
    };
    final filtered = _seed.where((r) {
      if (scope.userId != null && r.userId != scope.userId) return false;
      if (scope.department != null && r.department != scope.department) {
        return false;
      }
      return range.containsDate(r.date);
    }).toList();
    return ReportBuilder.build(
      records: filtered,
      range: range,
      queryTruncated: forceTruncated,
    );
  }

  @override
  Future<AttendanceReport> getDailyReport({
    required UserModel requester,
    String? userId,
    String? department,
    DateTime? referenceDate,
  }) {
    return _load(
      requester: requester,
      userId: userId,
      department: department,
      referenceDate: referenceDate,
      period: ReportPeriod.day,
    );
  }

  @override
  Future<AttendanceReport> getWeeklyReport({
    required UserModel requester,
    String? userId,
    String? department,
    DateTime? referenceDate,
  }) {
    return _load(
      requester: requester,
      userId: userId,
      department: department,
      referenceDate: referenceDate,
      period: ReportPeriod.week,
    );
  }

  @override
  Future<AttendanceReport> getMonthlyReport({
    required UserModel requester,
    String? userId,
    String? department,
    DateTime? referenceDate,
  }) {
    return _load(
      requester: requester,
      userId: userId,
      department: department,
      referenceDate: referenceDate,
      period: ReportPeriod.month,
    );
  }
}
