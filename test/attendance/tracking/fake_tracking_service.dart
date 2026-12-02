import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/attendance/tracking/service/tracking_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';

import '../fake_attendance_service.dart' show testSite;

/// In-memory tracking backend mirroring production transition rules
/// (pending→responded / pending→expired, identity-keyed responses,
/// staff authorization mirror). No Firestore involved.
///
/// Watch streams are controllable: mutate via the service methods (which
/// auto-emit) or push arbitrary snapshots with [emit] (reconnect and
/// duplicate-callback scenarios).
class FakeTrackingService extends TrackingService {
  FakeTrackingService({Map<String, LocationRequest>? seed, this.failWith})
    : _docs = Map.of(seed ?? {}),
      super();

  final Map<String, LocationRequest> _docs;
  final Map<String, StreamController<LocationRequest?>> _controllers = {};

  /// When set, every operation throws (error-path tests).
  final Exception? failWith;

  /// Number of ACCEPTED responses (idempotency proof: duplicates and
  /// superseded keys must not increment this).
  int responseWrites = 0;

  /// What the tracking result map resolves a responded fix against.
  /// Seeded so tests never reach Firestore; set to null to exercise the
  /// "company has no active site" path.
  SiteMatch? siteMatch = SiteMatch(
    site: testSite(),
    distanceMeters: 27,
  );

  /// Direct seed/replacement for scenario setup.
  void seed(LocationRequest request) {
    _docs[request.userId] = request;
  }

  LocationRequest? current(String uid) => _docs[uid];

  /// Push the current snapshot to listeners (reconnect / duplicate
  /// delivery simulation).
  void emit(String uid) {
    _controllers[uid]?.add(_docs[uid]);
  }

  Stream<LocationRequest?> _streamFor(String uid) async* {
    yield _docs[uid];
    final controller = _controllers.putIfAbsent(
      uid,
      () => StreamController<LocationRequest?>.broadcast(),
    );
    yield* controller.stream;
  }

  @override
  Future<LocationRequest?> getRequest(String employeeId) async {
    if (failWith != null) throw failWith!;
    return _docs[employeeId];
  }

  @override
  Stream<LocationRequest?> watchRequest(String employeeId) {
    return _streamFor(employeeId);
  }

  @override
  Future<void> requestLocation({
    required String employeeId,
    required String targetDepartment,
    required UserModel requester,
  }) async {
    if (failWith != null) throw failWith!;
    TrackingService.checkStaffAllowed(
      requester: requester,
      targetDepartment: targetDepartment,
    );
    _docs[employeeId] = LocationRequest(
      userId: employeeId,
      requestedBy: requester.uid,
      requestedAt: DateTime.now(),
      status: LocationRequest.pending,
    );
    emit(employeeId);
  }

  @override
  Future<bool> respondToRequest({
    required String employeeId,
    required DateTime requestedAtKey,
    required GeoPoint location,
  }) async {
    if (failWith != null) throw failWith!;
    final doc = _docs[employeeId];
    if (doc == null || doc.status != LocationRequest.pending) return false;
    final reqAt = doc.requestedAt;
    if (reqAt == null ||
        reqAt.millisecondsSinceEpoch != requestedAtKey.millisecondsSinceEpoch) {
      return false;
    }
    _docs[employeeId] = LocationRequest(
      userId: employeeId,
      requestedBy: doc.requestedBy,
      requestedAt: doc.requestedAt,
      status: LocationRequest.responded,
      lastKnownLocation: location,
      respondedAt: DateTime.now(),
    );
    responseWrites++;
    emit(employeeId);
    return true;
  }

  @override
  Future<bool> expireRequest({
    required String employeeId,
    required String targetDepartment,
    required UserModel requester,
  }) async {
    if (failWith != null) throw failWith!;
    TrackingService.checkStaffAllowed(
      requester: requester,
      targetDepartment: targetDepartment,
    );
    final doc = _docs[employeeId];
    if (doc == null || doc.status != LocationRequest.pending) return false;
    _docs[employeeId] = LocationRequest(
      userId: employeeId,
      requestedBy: doc.requestedBy,
      requestedAt: doc.requestedAt,
      status: LocationRequest.expired,
      lastKnownLocation: doc.lastKnownLocation,
      respondedAt: doc.respondedAt,
    );
    emit(employeeId);
    return true;
  }

  /// No Firestore: returns the seeded [siteMatch] (or null when a test
  /// wants the no-active-site path).
  @override
  Future<SiteMatch?> previewNearestSite(GeoPoint location) async {
    if (failWith != null) throw failWith!;
    return siteMatch;
  }

  Future<void> dispose() async {
    for (final c in _controllers.values) {
      await c.close();
    }
    _controllers.clear();
  }
}
