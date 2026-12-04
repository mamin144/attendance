import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:image_picker/image_picker.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/offline/connectivity_probe.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/features/attendance/offline/offline_capture.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_attendance_service.dart'
    show FakeAttendanceService, TestAttendanceCubit, testEmployee, testSite;

/// P2 routing tests (plain unit tests, real async): online path
/// preserved, offline branch, failure classification. Real SQLite via
/// FFI where the real capture service is exercised.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Directory tmp;

  // Offline work always belongs to a company (sessions record it).
  setUp(() => CompanyScope.set(id: 'A', name: 'Co A'));
  tearDown(CompanyScope.clear);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('attendance_routing_test_');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  String dbPath() =>
      '${tmp.path}/r_${DateTime.now().microsecondsSinceEpoch}.db';

  SiteModel site() => testSite();

  Future<void> seed({required String path}) async {
    final boot = OfflineBootstrapService(
      openDatabase: () =>
          OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
      siteService: _SeedSites(sites: [site()]),
      deviceIds: _FakeDevices(),
      currentUid: () => 'emp-1',
      clockMs: () => 1000000000000,
    );
    await boot.recordLoginSession(
      testEmployee().copyWith(boundDeviceId: 'android:abc123'),
    );
    await boot.refreshSiteCache();
  }

  OfflineCaptureService realCapture({required String path}) {
    return OfflineCaptureService(
      openDatabase: () =>
          OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
      bootstrap: OfflineBootstrapService(
        openDatabase: () =>
            OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
        siteService: _SeedSites(sites: [site()]),
        deviceIds: _FakeDevices(),
        currentUid: () => 'emp-1',
        clockMs: () => 1000000000000,
      ),
      photoDirectory: () async => '${tmp.path}/photos',
      clockMs: () => 1000000000000,
    );
  }

  TestAttendanceCubit cubit({
    FakeAttendanceService? service,
    ConnectivityProbe? connectivity,
    OfflineCaptureService? capture,
  }) {
    return TestAttendanceCubit(
      attendanceService: service ?? FakeAttendanceService(),
      currentUser: testEmployee(),
      positionProvider: () async =>
          MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 10.0),
      connectivity: connectivity,
      captureService: capture,
    );
  }

  Future<List<OfflineEvent>> rows(String path) async {
    final db = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    final list = await OfflineQueue(db).listByOwner('emp-1');
    await db.close();
    return list;
  }

  group('online path preserved', () {
    test('reachable Firebase uses the existing flow, writes no local row',
        () async {
      final path = dbPath();
      final c = cubit(
        connectivity: _FakeProbe(true),
        capture: realCapture(path: path),
      );
      await c.checkIn();
      expect(c.state.status, AttendanceStatus.success);
      expect(c.state.todayRecord, isNotNull);
      expect(await rows(path), isEmpty);
      await c.close();
    });
  });

  group('offline branch', () {
    test('no interface captures locally with pending message', () async {
      final path = dbPath();
      await seed(path: path);
      final c = cubit(
        connectivity: _FakeProbe(false),
        capture: realCapture(path: path),
      );
      await c.checkIn();
      expect(c.state.status, AttendanceStatus.savedOffline);
      expect(c.state.successMessage, contains('awaiting sync'));
      expect(c.state.successMessage, contains('1 pending'));
      expect(c.state.successMessage?.contains('successfully'), isNot(true));
      expect(c.state.todayRecord, isNull);
      expect(c.state.hasLocalCheckInToday, isTrue);
      expect(c.state.pendingOfflineCount, 1);
      expect((await rows(path)), hasLength(1));
      await c.close();
    });

    test('unreachable Firebase mid-flow captures locally', () async {
      final path = dbPath();
      await seed(path: path);
      final c = cubit(
        service: FakeAttendanceService(
          failWith: const SocketException('no route'),
        ),
        connectivity: _FakeProbe(true),
        capture: realCapture(path: path),
      );
      await c.checkIn();
      expect(c.state.status, AttendanceStatus.savedOffline);
      expect((await rows(path)), hasLength(1));
      await c.close();
    });

    test('one dropped connection is retried before going offline', () async {
      final path = dbPath();
      await seed(path: path);
      final svc = _FlakyService();
      final c = cubit(
        service: svc,
        connectivity: _FakeProbe(true),
        capture: realCapture(path: path),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      svc.failuresLeft = 1;
      await c.checkIn();
      expect(c.state.status, AttendanceStatus.success);
      expect(await rows(path), isEmpty);
      await c.close();
    });

    test('permission-denied never falls back offline', () async {
      final path = dbPath();
      await seed(path: path);
      final c = cubit(
        service: _DeniedService(),
        connectivity: _FakeProbe(true),
        capture: realCapture(path: path),
      );
      await c.checkIn();
      expect(c.state.status, AttendanceStatus.error);
      expect(c.state.successMessage, isNull);
      expect((await rows(path)), isEmpty);
      await c.close();
    });

    test('ambiguous online timeout surfaces unconfirmed, creates nothing',
        () async {
      final path = dbPath();
      await seed(path: path);
      final c = cubit(
        service: _TimeoutService(),
        connectivity: _FakeProbe(true),
        capture: realCapture(path: path),
      );
      await c.checkIn();
      expect(c.state.status, AttendanceStatus.unconfirmedWrite);
      expect(c.state.errorMessage, contains('may or may not'));
      expect(c.state.errorMessage, contains('avoid a duplicate'));
      expect((await rows(path)), isEmpty);
      await c.close();
    });

    test('rapid double-tap captures once', () async {
      final path = dbPath();
      await seed(path: path);
      final c = cubit(
        connectivity: _FakeProbe(false),
        capture: realCapture(path: path),
      );
      await Future.wait([c.checkIn(), c.checkIn()]);
      expect((await rows(path)), hasLength(1));
      await c.close();
    });
  });
}

class _FakeProbe implements ConnectivityProbe {
  _FakeProbe(this.interface);

  final bool interface;

  @override
  Future<bool> hasUsableInterface() async => interface;
}

class _SeedSites extends SiteService {
  _SeedSites({required List<SiteModel> sites}) : _sites = sites, super();

  final List<SiteModel> _sites;

  @override
  Future<List<SiteModel>> getSites({bool activeOnly = false}) async {
    if (!activeOnly) return List.of(_sites);
    return _sites.where((s) => s.isActive).toList();
  }
}

class _FakeDevices extends DeviceIdentityProvider {
  @override
  Future<DeviceIdentity> current() async {
    return const DeviceIdentity(id: 'android:abc123', label: 'Test');
  }
}

/// Online probe succeeds; the write itself is refused.
class _DeniedService extends FakeAttendanceService {
  _DeniedService() : super();

  @override
  Future<AttendanceRecord> checkIn({
    required UserModel user,
    XFile? photo,
    required GeoPoint location,
    double? accuracy,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    throw FirebaseException(plugin: 'firestore', code: 'permission-denied');
  }
}

/// Online probe succeeds; the write times out ambiguously.
class _TimeoutService extends FakeAttendanceService {
  _TimeoutService() : super();

  @override
  Future<AttendanceRecord> checkIn({
    required UserModel user,
    XFile? photo,
    required GeoPoint location,
    double? accuracy,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    throw TimeoutException('hung commit');
  }
}

/// Reaches Firebase after [failuresLeft] dropped connections.
class _FlakyService extends FakeAttendanceService {
  int failuresLeft = 0;

  @override
  Future<SiteMatch> previewNearestSite(
    GeoPoint location, {
    double? accuracy,
    List<String> allowedSiteIds = const [],
  }) async {
    if (failuresLeft > 0) {
      failuresLeft--;
      throw const SocketException('connection reset');
    }
    return super.previewNearestSite(
      location,
      accuracy: accuracy,
      allowedSiteIds: allowedSiteIds,
    );
  }
}
