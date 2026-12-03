import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/company/company_session.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:attendance/features/attendance/offline/offline_session_store.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';

import '../../auth/company_session_test.dart' show FakeCompanyRepository;

class _Sites extends SiteService {
  _Sites() : super();
  @override
  Future<List<SiteModel>> getSites({bool activeOnly = false}) async => [
    SiteModel(
      id: 'site-a',
      name: 'HQ',
      latitude: 30.05,
      longitude: 31.24,
      radiusMeters: 100,
      isActive: true,
      createdBy: 'admin',
      createdAt: DateTime(2026, 1, 1),
    ),
  ];
}

class _Devices extends DeviceIdentityProvider {
  const _Devices();
  @override
  Future<DeviceIdentity> current() async =>
      const DeviceIdentity(id: 'android:abc123', label: 'test');
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('attendance_co_'));
  tearDown(() {
    CompanyScope.clear();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  String dbPath() =>
      '${tmp.path}/c_${DateTime.now().microsecondsSinceEpoch}.db';

  OfflineEvent event({String? companyId}) => OfflineEvent.createCheckIn(
    ownerUid: 'emp-1',
    eventTime: DateTime(2026, 10, 5, 9, 30),
    latitude: 30.05,
    longitude: 31.24,
    siteId: 'site-a',
    siteName: 'HQ',
    siteLatitude: 30.05,
    siteLongitude: 31.24,
    siteRadiusMeters: 100,
    siteCachedAtMs: 1,
    deviceId: 'android:abc123',
    userName: 'Sara',
    department: 'HR',
    companyId: companyId,
  );

  UserModel user({String role = 'employee', String? companyId = 'A'}) =>
      UserModel(
        uid: 'emp-1',
        name: 'Sara',
        email: 's@x.com',
        phoneNumber: '',
        title: '',
        department: 'HR',
        role: role,
        companyIds: [?companyId],
        boundDeviceId: 'android:abc123',
        createdAt: Timestamp.now(),
      );

  OfflineBootstrapService boot(String path) => OfflineBootstrapService(
    openDatabase: () =>
        OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
    siteService: _Sites(),
    deviceIds: const _Devices(),
    currentUid: () => 'emp-1',
    clockMs: () => DateTime.now().millisecondsSinceEpoch,
  );

  test('migration 7->8 keeps rows and adds companyId', () async {
    final path = dbPath();
    final v7 = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
      version: 7,
    );
    final row = event().toMap()
      ..remove('companyId')
      ..remove('faceMethod')
      ..remove('faceScore')
      ..remove('faceVerified');
    await v7.insert('offline_events', row);
    await v7.close();

    final v8 = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
      version: 8,
    );
    expect(await v8.getVersion(), 8);
    final cols = (await v8.rawQuery(
      'PRAGMA table_info(offline_session)',
    )).map((r) => r['name']).toList();
    expect(cols, containsAll(['companyId', 'companyName']));
    final back = await OfflineQueue(v8).getById(row['eventId'] as String);
    expect(back, isNotNull);
    expect(back!.companyId, isNull);
    await v8.close();
  });

  test('migration 8->9 keeps rows and reads them as no face check', () async {
    final path = dbPath();
    final v8 = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
      version: 8,
    );
    final row = event().toMap()
      ..remove('faceMethod')
      ..remove('faceScore')
      ..remove('faceVerified');
    await v8.insert('offline_events', row);
    await v8.close();

    final v9 = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    expect(await v9.getVersion(), 9);
    final back = await OfflineQueue(v9).getById(row['eventId'] as String);
    expect(back, isNotNull);
    expect(back!.face.method, 'none');
    expect(back.face.verified, isFalse);
    await v9.close();
  });

  test('offline event keeps its company after scope switch', () async {
    CompanyScope.set(id: 'A', name: 'Co A');
    final e = event();
    expect(e.companyId, 'A');
    CompanyScope.set(id: 'B', name: 'Co B');
    final db = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    await OfflineQueue(db).insertEvent(e);
    final back = await OfflineQueue(db).getById(e.eventId);
    await db.close();
    expect(back!.companyId, 'A');
  });

  test('offline start restores company scope from session', () async {
    final path = dbPath();
    CompanyScope.set(id: 'A', name: 'Co A');
    final service = boot(path);
    expect(await service.recordLoginSession(user()), isTrue);
    await service.refreshSiteCache();
    CompanyScope.clear();

    final decision = await boot(path).evaluateStartup();
    expect(decision.eligible, isTrue);
    expect(decision.user!.companyIds, ['A']);
    expect(CompanyScope.currentId, 'A');
    expect(CompanyScope.currentName, 'Co A');
  });

  test('offline start without a cached company is denied', () async {
    final path = dbPath();
    final service = boot(path);
    expect(await service.recordLoginSession(user(companyId: null)), isTrue);
    await service.refreshSiteCache();
    final decision = await boot(path).evaluateStartup();
    expect(decision.eligible, isFalse);
    expect(CompanyScope.currentId, isNull);
  });

  test(
    'owner with a saved company that still exists skips the picker',
    () async {
      final path = dbPath();
      final service = boot(path);
      await service.recordLoginSession(user(role: 'owner', companyId: null));
      await service.rememberCompany(uid: 'emp-1', id: 'B', name: 'Co B');
      final resolver = CompanySessionResolver(
        repository: FakeCompanyRepository({'B': 'Co B'}),
        rememberedCompany: service.rememberedCompanyFor,
      );
      final r = await resolver.resolve(user(role: 'owner', companyId: null));
      expect(r, isA<CompanyReady>());
      expect(CompanyScope.currentId, 'B');
    },
  );

  test('owner with a saved company that was deleted gets the picker', () async {
    final path = dbPath();
    final service = boot(path);
    await service.recordLoginSession(user(role: 'owner', companyId: null));
    await service.rememberCompany(uid: 'emp-1', id: 'gone', name: 'Old');
    final resolver = CompanySessionResolver(
      repository: FakeCompanyRepository({'B': 'Co B'}),
      rememberedCompany: service.rememberedCompanyFor,
    );
    final r = await resolver.resolve(user(role: 'owner', companyId: null));
    expect(r, isA<CompanyNeedsPicker>());

    final db = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    final s = await OfflineSessionStore(db).getSession();
    await db.close();
    expect(s!.companyId, 'gone');
  });
}
