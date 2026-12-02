import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/location/location_trust.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/features/attendance/offline/offline_capture.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// P2 capture tests: real SQLite via FFI in plain unit tests (real
/// async). No Firestore, no network, no tracking.
void main() {
  // Offline work always belongs to a company (sessions record it).
  setUp(() => CompanyScope.set(id: 'A', name: 'Co A'));
  tearDown(CompanyScope.clear);

  setUpAll(() {
    sqfliteFfiInit();
  });

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('attendance_capture_test_');
  });

  tearDown(() {
    AttendanceService.setRequirePhoto(false);
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  String dbPath() =>
      '${tmp.path}/c_${DateTime.now().microsecondsSinceEpoch}.db';

  SiteModel site({
    String id = 'site-a',
    String name = 'HQ',
    double lat = 30.0507,
    double lng = 31.2489,
    double radius = 100.0,
    bool active = true,
  }) => SiteModel(
    id: id,
    name: name,
    latitude: lat,
    longitude: lng,
    radiusMeters: radius,
    isActive: active,
    createdBy: 'admin',
    createdAt: DateTime(2026, 1, 1),
  );

  UserModel user({
    String uid = 'emp-1',
    String status = UserModel.statusActive,
    String? binding = 'android:abc123',
  }) => UserModel(
    uid: uid,
    name: 'Sara',
    email: 'sara@company.com',
    phoneNumber: '01000000001',
    title: 'Rep',
    department: 'HR',
    role: 'employee',
    status: status,
    createdAt: Timestamp.now(),
    boundDeviceId: binding,
  );

  AttendanceRecord todayRecord({DateTime? checkIn, DateTime? checkOut}) =>
      AttendanceRecord(
        id: 'emp-1_0',
        userId: 'emp-1',
        userName: 'Sara',
        department: 'HR',
        date: DateTime(2026, 10, 5),
        checkInTime: checkIn,
        checkOutTime: checkOut,
        createdAt: DateTime(2026, 10, 5),
      );

  Future<void> seed({
    required String path,
    List<SiteModel>? sites,
    int seedMs = 1000000000000,
    String uid = 'emp-1',
    UserModel? asUser,
  }) async {
    final boot = OfflineBootstrapService(
      openDatabase: () =>
          OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
      siteService: _FakeSites(sites: sites ?? [site()]),
      deviceIds: _FakeDevices(),
      currentUid: () => uid,
      clockMs: () => seedMs,
    );
    await boot.recordLoginSession(asUser ?? user(uid: uid));
    await boot.refreshSiteCache();
  }

  OfflineCaptureService capture({
    required String path,
    List<SiteModel>? sites,
    int nowMs = 1000000000000,
    String uid = 'emp-1',
    DeviceIdentityProvider? devices,
  }) {
    return OfflineCaptureService(
      openDatabase: () =>
          OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
      bootstrap: OfflineBootstrapService(
        openDatabase: () =>
            OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
        siteService: _FakeSites(sites: sites ?? [site()]),
        deviceIds: devices ?? _FakeDevices(),
        currentUid: () => uid,
        clockMs: () => nowMs,
      ),
      photoDirectory: () async => '${tmp.path}/photos',
      clockMs: () => nowMs,
    );
  }

  Future<Position> insideFix() async =>
      MockGeolocator.positionAt(30.0507 + 0.0004, 31.2489, accuracy: 10.0);

  group('pure GPS policy', () {
    final sites = [site()];

    test('clearly inside qualifies (d + a <= R)', () {
      // ~90m away, accuracy 5m -> 95 <= 100.
      const lat = 30.0507 + 0.00081;
      final pick = selectEligibleSite(
        latitude: lat,
        longitude: 31.2489,
        accuracy: 5.0,
        sites: sites,
      );
      expect(pick, isNotNull);
      expect(pick!.site.id, 'site-a');
      expect(
        readingVerdict(
          latitude: lat,
          longitude: 31.2489,
          accuracy: 5.0,
          sites: sites,
        ),
        OfflineGpsVerdict.inside,
      );
    });

    test('clearly outside rejects (d - a > R)', () {
      // ~222m away, accuracy 10m -> 212 > 100.
      const lat = 30.0507 + 0.002;
      expect(
        selectEligibleSite(
          latitude: lat,
          longitude: 31.2489,
          accuracy: 10.0,
          sites: sites,
        ),
        isNull,
      );
      expect(
        readingVerdict(
          latitude: lat,
          longitude: 31.2489,
          accuracy: 10.0,
          sites: sites,
        ),
        OfflineGpsVerdict.outside,
      );
    });

    test('overlapping boundary is ambiguous, never chosen', () {
      // ~90m away, accuracy 20m -> interval [70, 110] overlaps 100.
      const lat = 30.0507 + 0.00081;
      expect(
        selectEligibleSite(
          latitude: lat,
          longitude: 31.2489,
          accuracy: 20.0,
          sites: sites,
        ),
        isNull,
      );
      expect(
        readingVerdict(
          latitude: lat,
          longitude: 31.2489,
          accuracy: 20.0,
          sites: sites,
        ),
        OfflineGpsVerdict.ambiguous,
      );
    });

    test('a coarse cold-GPS outlier does NOT reject as outside', () {
      // The reported field bug: an employee standing inside the site was
      // refused with "outside allowed range - 11448m".
      //
      // Crucially the bad sample was PRECISE (small accuracy) yet wrong,
      // which is exactly why accuracy alone cannot catch it. The
      // defence is agreement between samples, asserted next.
      const lat = 30.0507 + 0.102; // ~11.3km north of the site
      expect(
        readingVerdict(
          latitude: lat,
          longitude: 31.2489,
          accuracy: 12.0, // reported as "good" despite being wrong
          sites: sites,
        ),
        OfflineGpsVerdict.outside,
        reason: 'a precise-looking outlier still reads as outside per-sample',
      );
      // ...but a sequence that disagrees with itself has NOT converged,
      // so it must never be allowed to reject anyone.
      expect(
        readingsConverged([
          (latitude: lat, longitude: 31.2489),
          (latitude: 30.0507, longitude: 31.2489), // the real position
        ]),
        isFalse,
      );
    });

    test('settled readings converge and may reject', () {
      // Two samples that agree are evidence; the outside verdict stands.
      expect(
        readingsConverged([
          (latitude: 30.0507 + 0.002, longitude: 31.2489),
          (latitude: 30.0507 + 0.00201, longitude: 31.2489),
        ]),
        isTrue,
      );
    });

    test('a single sample is inconclusive but accepted', () {
      expect(readingsConverged(const []), isTrue);
      expect(
        readingsConverged([(latitude: 30.0507, longitude: 31.2489)]),
        isTrue,
      );
    });

    test('a coarse fix still resolves to inside when it qualifies', () {
      // Accuracy must not block a legitimate acceptance.
      expect(
        readingVerdict(
          latitude: 30.0507, // on the site centre: d = 0
          longitude: 31.2489,
          accuracy: 60.0, // coarse (above the reject ceiling) but 0+60 <= 100
          sites: sites,
        ),
        OfflineGpsVerdict.inside,
      );
      // ...and a coarse fix that does NOT qualify is still not "outside".
      expect(
        readingVerdict(
          latitude: 30.0507 + 0.00081, // ~90m away: 90+60 = 150 > 100
          longitude: 31.2489,
          accuracy: 60.0,
          sites: sites,
        ),
        OfflineGpsVerdict.ambiguous,
      );
    });

    test('a precise fix far away still rejects as outside', () {
      // The safety property must survive: a good fix genuinely outside
      // every radius is still an immediate refusal.
      const lat = 30.0507 + 0.002; // ~222m away
      expect(
        readingVerdict(
          latitude: lat,
          longitude: 31.2489,
          accuracy: 10.0,
          sites: sites,
        ),
        OfflineGpsVerdict.outside,
      );
    });

    test('accuracy exactly at the ceiling still rejects', () {
      // Documented boundary: the gate is inclusive.
      const lat = 30.0507 + 0.002;
      expect(
        readingVerdict(
          latitude: lat,
          longitude: 31.2489,
          accuracy: maxAccuracyForOutsideRejectMeters,
          sites: sites,
        ),
        OfflineGpsVerdict.outside,
      );
    });

    test('invalid accuracy/coords yield invalid', () {
      for (final bad in <double?>[null, -1.0, double.nan, double.infinity]) {
        expect(
          readingVerdict(
            latitude: 30.0507,
            longitude: 31.2489,
            accuracy: bad,
            sites: sites,
          ),
          OfflineGpsVerdict.invalid,
        );
        expect(
          selectEligibleSite(
            latitude: 30.0507,
            longitude: 31.2489,
            accuracy: bad,
            sites: sites,
          ),
          isNull,
        );
      }
      expect(
        readingVerdict(
          latitude: double.nan,
          longitude: 31.2489,
          accuracy: 5.0,
          sites: sites,
        ),
        OfflineGpsVerdict.invalid,
      );
    });

    test('nearest inside site wins deterministically', () {
      final two = [
        site(id: 'far', name: 'Far', lat: 30.0507, lng: 31.2489),
        site(id: 'near', name: 'Near', lat: 30.0510, lng: 31.2490),
      ];
      final pick = selectEligibleSite(
        latitude: 30.0510,
        longitude: 31.2490,
        accuracy: 5.0,
        sites: two,
      );
      expect(pick!.site.id, 'near');
    });

    test('inactive sites never qualify', () {
      expect(
        selectEligibleSite(
          latitude: 30.0507,
          longitude: 31.2489,
          accuracy: 5.0,
          sites: [site(active: false)],
        ),
        isNull,
      );
    });
  });

  group('captureCheckIn', () {
    test('stores a pending row with frozen day identity', () async {
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path);
      final result = await service.captureCheckIn(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
      );

      final event = result.event;
      expect(event.status, OfflineEventStatus.pending);
      expect(event.syncedAtMs, isNull);
      expect(event.photoLocalPath, isNull);
      expect(event.siteCacheStale, isFalse);
      expect(event.deviceId, 'android:abc123');
      expect(event.userName, 'Sara');
      expect(event.department, 'HR');
      expect(event.siteId, 'site-a');
      expect(event.siteName, 'HQ');
      expect(result.pendingCount, 1);

      // Frozen across close/reopen: identical values, same identity.
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final back =
          (await OfflineQueue(db).getById(event.eventId))!;
      await db.close();
      expect(back, event);
      expect(back.dayBucket, event.dayBucket);
      expect(back.serverDocId, event.serverDocId);
      expect(back.deviceEventTimeMs, 1000000000000);
    });

    test('stale cache stamps immutable evidence', () async {
      const seedMs = 1000000000000;
      const nowMs = seedMs + 2 * 86400000;
      final path = dbPath();
      await seed(path: path, seedMs: seedMs);
      final service = capture(path: path, nowMs: nowMs);
      final result = await service.captureCheckIn(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
      );
      expect(result.event.siteCacheStale, isTrue);
      expect(result.event.siteCachedAtMs, seedMs);
    });

    test('clearly outside creates nothing', () async {
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path);
      await expectLater(
        service.captureCheckIn(
          user: user(),
          readPosition: () async => MockGeolocator.positionAt(
            30.0507 + 0.002,
            31.2489,
            accuracy: 10.0,
          ),
          photoRequired: false,
        ),
        throwsA(isA<AppException>()),
      );
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      expect(await OfflineQueue(db).listByOwner('emp-1'), isEmpty);
      await db.close();
    });

    test('ambiguous readings retry at most three times then fail', () async {
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path);
      var calls = 0;
      await expectLater(
        service.captureCheckIn(
          user: user(),
          readPosition: () async {
            calls++;
            return MockGeolocator.positionAt(
              30.0507 + 0.00081,
              31.2489,
              accuracy: 20.0,
            );
          },
          photoRequired: false,
        ),
        throwsA(isA<AppException>()),
      );
      expect(calls, OfflineCaptureService.maxReadingsPerAttempt);
    });

    test('missing session, mismatch, and bad cache deny capture', () async {
      final empty = capture(path: dbPath());
      await expectLater(
        empty.captureCheckIn(
          user: user(),
          readPosition: insideFix,
          photoRequired: false,
        ),
        throwsA(isA<AppException>()),
      );

      final path = dbPath();
      await seed(path: path);
      final mismatch = capture(
        path: path,
        devices: _FakeDevices(id: 'android:other'),
      );
      await expectLater(
        mismatch.captureCheckIn(
          user: user(),
          readPosition: insideFix,
          photoRequired: false,
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('second check-in same day is rejected; concurrent pair writes once',
        () async {
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path);
      await service.captureCheckIn(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
      );
      await expectLater(
        service.captureCheckIn(
          user: user(),
          readPosition: insideFix,
          photoRequired: false,
        ),
        throwsA(isA<AppException>()),
      );

      final path2 = dbPath();
      await seed(path: path2);
      final racing = capture(path: path2);
      var failures = 0;
      Future<void> attempt(int delayMs) async {
        try {
          await racing.captureCheckIn(
            user: user(),
            readPosition: () async {
              await Future.delayed(Duration(milliseconds: delayMs));
              return insideFix();
            },
            photoRequired: false,
          );
        } on AppException {
          failures++;
        }
      }

      await Future.wait([attempt(5), attempt(80)]);
      expect(failures, 1);
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path2,
      );
      expect(await OfflineQueue(db).listByOwner('emp-1'), hasLength(1));
      await db.close();
    });

    test('required photo is enforced and stored under the event id',
        () async {
      AttendanceService.setRequirePhoto(true);
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path);

      await expectLater(
        service.captureCheckIn(
          user: user(),
          readPosition: insideFix,
          photoRequired: true,
        ),
        throwsA(isA<AppException>()),
      );

      final photoFile = File('${tmp.path}/shot.jpg');
      await photoFile.writeAsBytes(List.filled(64, 7));
      final result = await service.captureCheckIn(
        user: user(),
        readPosition: insideFix,
        photo: XFile(photoFile.path),
        photoRequired: true,
      );
      final stored = File(result.event.photoLocalPath!);
      expect(stored.existsSync(), isTrue);
      expect(stored.path.contains(result.event.eventId), isTrue);
      expect(await stored.readAsBytes(), List.filled(64, 7));
    });

    test('no photo means a null path, never fabricated', () async {
      final path = dbPath();
      await seed(path: path);
      final result = await capture(path: path).captureCheckIn(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
      );
      expect(result.event.photoLocalPath, isNull);
    });
  });

  group('captureCheckOut', () {
    test('needs local or known check-in evidence', () async {
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path);
      await expectLater(
        service.captureCheckOut(
          user: user(),
          readPosition: insideFix,
          photoRequired: false,
          todayRecordEvidence: null,
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('succeeds after a local check-in with independent snapshot',
        () async {
      final path = dbPath();
      await seed(
        path: path,
        sites: [
          site(),
          site(id: 'site-b', name: 'Plant', lat: 30.0600, lng: 31.2600),
        ],
      );
      final morning = capture(path: path, nowMs: 1000000000000);
      await morning.captureCheckIn(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
      );
      final evening = capture(path: path, nowMs: 1000000000000 + 8 * 3600000);
      final result = await evening.captureCheckOut(
        user: user(),
        readPosition: () async => MockGeolocator.positionAt(
          30.0600,
          31.2600,
          accuracy: 10.0,
        ),
        photoRequired: false,
        todayRecordEvidence: null,
      );
      expect(result.event.kind, OfflineEventKind.checkOut);
      expect(result.event.siteId, 'site-b');
      expect(result.event.siteName, 'Plant');
      expect(result.pendingCount, 2);

      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final rows = await OfflineQueue(db).listByOwner('emp-1');
      await db.close();
      expect(rows, hasLength(2));
      final checkIn = rows.firstWhere(
        (e) => e.kind == OfflineEventKind.checkIn,
      );
      expect(checkIn.siteId, 'site-a');
    });

    test('accepts cached server check-in evidence; blocks earlier checkout',
        () async {
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path, nowMs: 1000000000000 + 3600000);
      final evidence = todayRecord(
        checkIn: DateTime.fromMillisecondsSinceEpoch(1000000000000),
      );
      final result = await service.captureCheckOut(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
        todayRecordEvidence: evidence,
      );
      expect(result.event.kind, OfflineEventKind.checkOut);

      final earlyPath = dbPath();
      await seed(path: earlyPath);
      final early = capture(
        path: earlyPath,
        nowMs: 1000000000000 - 1000,
      );
      await expectLater(
        early.captureCheckOut(
          user: user(),
          readPosition: insideFix,
          photoRequired: false,
          todayRecordEvidence: todayRecord(
            checkIn: DateTime.fromMillisecondsSinceEpoch(1000000000000 + 5000),
          ),
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('second check-out same day is rejected', () async {
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path);
      await service.captureCheckIn(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
      );
      await service.captureCheckOut(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
        todayRecordEvidence: null,
      );
      await expectLater(
        service.captureCheckOut(
          user: user(),
          readPosition: insideFix,
          photoRequired: false,
          todayRecordEvidence: null,
        ),
        throwsA(isA<AppException>()),
      );
    });
  });

  group('mock location rejection (WP-01)', () {
    Future<Position> mockedFix() async => MockGeolocator.positionAt(
      30.0507 + 0.0004,
      31.2489,
      accuracy: 5.0,
      isMocked: true,
    );

    test('rejects a mocked check-in and writes no queue row', () async {
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path);

      await expectLater(
        service.captureCheckIn(
          user: user(),
          readPosition: mockedFix,
          photoRequired: false,
        ),
        throwsA(isA<MockLocationDetectedException>()),
      );

      final summary = await service.localSummary(ownerUid: 'emp-1');
      expect(summary.pendingCount, 0);
      expect(summary.hasLocalCheckInToday, isFalse);

      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final rows = await OfflineQueue(db).listByOwner('emp-1');
      await db.close();
      expect(rows, isEmpty);
    });

    test('rejects a mocked check-out without touching the queued day',
        () async {
      final path = dbPath();
      await seed(path: path);
      final morning = capture(path: path);
      await morning.captureCheckIn(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
      );

      final evening = capture(path: path, nowMs: 1000000000000 + 8 * 3600000);
      await expectLater(
        evening.captureCheckOut(
          user: user(),
          readPosition: mockedFix,
          photoRequired: false,
          todayRecordEvidence: todayRecord(checkIn: DateTime(2026, 10, 5)),
        ),
        throwsA(isA<MockLocationDetectedException>()),
      );

      final summary = await evening.localSummary(ownerUid: 'emp-1');
      expect(summary.pendingCount, 1);

      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final rows = await OfflineQueue(db).listByOwner('emp-1');
      await db.close();
      expect(rows, hasLength(1));
      expect(rows.single.kind, OfflineEventKind.checkIn);
    });
  });

  group('localSummary + isolation', () {
    test('summary reflects pending rows; unknown owner sees nothing',
        () async {
      final path = dbPath();
      await seed(path: path);
      final service = capture(path: path);
      expect(
        await service.localSummary(ownerUid: 'emp-1'),
        const OfflineLocalSummary(pendingCount: 0, hasLocalCheckInToday: false),
      );
      await service.captureCheckIn(
        user: user(),
        readPosition: insideFix,
        photoRequired: false,
      );
      final summary = await service.localSummary(ownerUid: 'emp-1');
      expect(summary.pendingCount, 1);
      expect(summary.hasLocalCheckInToday, isTrue);
      expect(
        await service.localSummary(ownerUid: 'emp-2'),
        const OfflineLocalSummary(pendingCount: 0, hasLocalCheckInToday: false),
      );
    });
  });
}

class _FakeSites extends SiteService {
  _FakeSites({List<SiteModel> sites = const []})
    : _sites = List.of(sites),
      super();

  final List<SiteModel> _sites;

  @override
  Future<List<SiteModel>> getSites({bool activeOnly = false}) async {
    if (!activeOnly) return List.of(_sites);
    return _sites.where((s) => s.isActive).toList();
  }
}

class _FakeDevices extends DeviceIdentityProvider {
  _FakeDevices({this.id = 'android:abc123'});

  final String? id;

  @override
  Future<DeviceIdentity> current() async {
    if (id == null) throw AppException(message: 'no device');
    return DeviceIdentity(id: id!, label: 'Test device');
  }
}
