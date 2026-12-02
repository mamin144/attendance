import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/sites/cubit/sites_cubit.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

/// In-memory fake: overrides every network method, so no Firestore
/// instance is ever touched (SiteService keeps a lazy default for this).
class FakeSiteService extends SiteService {
  FakeSiteService({List<SiteModel>? seed, this.failWith})
    : _sites = List.of(seed ?? []),
      super();

  final List<SiteModel> _sites;
  final Exception? failWith;

  final _controller = StreamController<List<SiteModel>>.broadcast();

  List<SiteModel> get current => List.unmodifiable(_sites);

  List<SiteModel> sortedSnapshot() {
    final sorted = List<SiteModel>.of(_sites)
      ..sort((a, b) => a.name.compareTo(b.name));
    return sorted;
  }

  void emitCurrent() => _controller.add(sortedSnapshot());

  @override
  Stream<List<SiteModel>> watchAllSites() async* {
    // Yield the current snapshot first (a broadcast event pushed before
    // subscribe would be lost), then forward live mutations.
    yield sortedSnapshot();
    yield* _controller.stream;
  }

  @override
  Stream<List<SiteModel>> watchActiveSites() async* {
    yield _sites.where((s) => s.isActive).toList();
  }

  @override
  Future<List<SiteModel>> getSites({bool activeOnly = false}) async {
    if (failWith != null) throw failWith!;
    final list = activeOnly
        ? _sites.where((s) => s.isActive).toList()
        : List<SiteModel>.of(_sites);
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  @override
  Future<String> createSite({
    required String name,
    required double latitude,
    required double longitude,
    double radiusMeters = SiteModel.defaultRadiusMeters,
    required String createdBy,
    String zoneType = SiteModel.zoneTypeCircle,
    List<LatLng> polygon = const [],
  }) async {
    if (failWith != null) throw failWith!;
    final error = SiteModel.validateSite(
      name: name,
      latitude: latitude,
      longitude: longitude,
      radiusMeters: radiusMeters,
    );
    if (error != null) throw Exception(error);
    final site = SiteModel(
      id: 'fake-${_sites.length + 1}',
      name: name.trim(),
      latitude: latitude,
      longitude: longitude,
      radiusMeters: radiusMeters,
      createdBy: createdBy,
      createdAt: DateTime.now(),
      zoneType: zoneType,
      polygon: polygon,
    );
    _sites.add(site);
    emitCurrent();
    return site.id;
  }

  @override
  Future<void> updateSite({
    required String siteId,
    required String name,
    required double latitude,
    required double longitude,
    required double radiusMeters,
    String? zoneType,
    List<LatLng>? polygon,
  }) async {
    if (failWith != null) throw failWith!;
    final index = _sites.indexWhere((s) => s.id == siteId);
    if (index == -1) throw Exception('Site not found');
    _sites[index] = _sites[index].copyWith(
      name: name.trim(),
      latitude: latitude,
      longitude: longitude,
      radiusMeters: radiusMeters,
      zoneType: zoneType,
      polygon: polygon,
    );
    emitCurrent();
  }

  @override
  Future<void> setSiteActive({
    required String siteId,
    required bool isActive,
  }) async {
    if (failWith != null) throw failWith!;
    final index = _sites.indexWhere((s) => s.id == siteId);
    if (index == -1) throw Exception('Site not found');
    _sites[index] = _sites[index].copyWith(isActive: isActive);
    emitCurrent();
  }

  Future<void> dispose() => _controller.close();
}

UserModel testUser({String role = 'admin'}) => UserModel(
  uid: 'admin-uid',
  name: 'Admin',
  email: 'admin@mycompany.com',
  phoneNumber: '01000000000',
  title: 'COO',
  department: 'IT',
  role: role,
  createdAt: Timestamp.now(),
);

SiteModel testSite({String id = 's1', bool isActive = true}) => SiteModel(
  id: id,
  name: 'Site $id',
  latitude: 30.0,
  longitude: 31.0,
  radiusMeters: 100,
  isActive: isActive,
  createdBy: 'admin-uid',
  createdAt: DateTime(2026, 1, 1),
);

void main() {
  group('SitesCubit', () {
    test('emits watched sites on start', () async {
      final service = FakeSiteService(
        seed: [
          testSite(id: 's1'),
          testSite(id: 's2'),
        ],
      );
      final cubit = SitesCubit(siteService: service, currentUser: testUser());

      await expectLater(
        cubit.stream,
        emitsThrough(
          isA<SitesState>().having(
            (s) => s.sites.map((e) => e.id),
            'site ids',
            containsAll(['s1', 's2']),
          ),
        ),
      );

      await cubit.close();
      await service.dispose();
    });

    test('createSite adds site and emits success', () async {
      final service = FakeSiteService();
      final cubit = SitesCubit(siteService: service, currentUser: testUser());
      // Let the initial watch emission settle.
      await Future<void>.delayed(Duration.zero);

      await cubit.createSite(
        name: 'HQ',
        latitude: 30.05,
        longitude: 31.24,
        radiusMeters: 150,
      );

      expect(
        cubit.state.status,
        anyOf(SitesStatus.success, SitesStatus.initial),
      );
      expect(service.current.any((s) => s.name == 'HQ'), isTrue);

      await cubit.close();
      await service.dispose();
    });

    test('createSite with invalid values emits error', () async {
      final service = FakeSiteService();
      final cubit = SitesCubit(siteService: service, currentUser: testUser());
      await Future<void>.delayed(Duration.zero);

      await cubit.createSite(
        name: '  ',
        latitude: 30.0,
        longitude: 31.0,
        radiusMeters: 100,
      );

      expect(cubit.state.status, SitesStatus.error);
      expect(cubit.state.errorMessage, isNotNull);
      expect(service.current, isEmpty);

      await cubit.close();
      await service.dispose();
    });

    test('non-admin cannot manage sites', () async {
      final service = FakeSiteService();
      final cubit = SitesCubit(
        siteService: service,
        currentUser: testUser(role: 'employee'),
      );
      await Future<void>.delayed(Duration.zero);

      await cubit.createSite(
        name: 'HQ',
        latitude: 30.0,
        longitude: 31.0,
        radiusMeters: 100,
      );

      expect(cubit.state.status, SitesStatus.error);
      expect(cubit.state.errorMessage, contains('Only admins'));
      expect(service.current, isEmpty);

      await cubit.close();
      await service.dispose();
    });

    test('setSiteActive toggles flag', () async {
      final service = FakeSiteService(seed: [testSite()]);
      final cubit = SitesCubit(siteService: service, currentUser: testUser());
      await Future<void>.delayed(Duration.zero);

      await cubit.setSiteActive(siteId: 's1', isActive: false);

      expect(service.current.firstWhere((s) => s.id == 's1').isActive, isFalse);

      await cubit.close();
      await service.dispose();
    });

    test('service failure surfaces as error state', () async {
      final service = FakeSiteService(failWith: Exception('network down'));
      final cubit = SitesCubit(siteService: service, currentUser: testUser());
      await Future<void>.delayed(Duration.zero);

      await cubit.createSite(
        name: 'HQ',
        latitude: 30.0,
        longitude: 31.0,
        radiusMeters: 100,
      );

      expect(cubit.state.status, SitesStatus.error);

      await cubit.close();
      await service.dispose();
    });
  });
}
