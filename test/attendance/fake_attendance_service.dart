import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/offline/attendance_review_service.dart';
import 'package:attendance/features/attendance/offline/connectivity_probe.dart';
import 'package:attendance/features/attendance/offline/offline_capture.dart';
import 'package:attendance/features/attendance/offline/offline_sync.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

/// Shared Phase 2 test doubles. No Firebase instances are touched:
/// [FakeAttendanceService] overrides every network method (the production
/// constructor keeps lazy Firestore defaults for exactly this reason).

UserModel testEmployee({List<String> assignedSiteIds = const []}) =>
    UserModel(
      uid: 'emp-1',
      name: 'Test Employee',
      email: 'emp@mycompany.com',
      phoneNumber: '01000000001',
      title: 'Junior',
      department: 'Sales',
      role: 'employee',
      createdAt: Timestamp.now(),
      assignedSiteIds: assignedSiteIds,
    );

SiteModel testSite({
  String id = 'site-a',
  String name = 'Site A',
  double lat = 30.0507,
  double lng = 31.2489,
  double radius = 100.0,
  bool isActive = true,
}) => SiteModel(
  id: id,
  name: name,
  latitude: lat,
  longitude: lng,
  radiusMeters: radius,
  isActive: isActive,
  createdBy: 'admin-uid',
  createdAt: DateTime(2026, 1, 1),
);

/// In-memory attendance backend mirroring production semantics
/// (snapshots, guards, cross-site checkout) without Firestore.
class FakeAttendanceService extends AttendanceService {
  FakeAttendanceService({List<SiteModel>? sites, this.failWith})
    : _sites = List.of(sites ?? [testSite()]),
      super();

  final List<SiteModel> _sites;
  final Exception? failWith;

  AttendanceRecord? todayRecord;

  /// Assignment list the cubit handed to the last online punch. Lets
  /// tests prove the refreshed (live) value is used instead of the
  /// login-time [UserModel.assignedSiteIds] snapshot.
  List<String>? lastCheckInAllowedSiteIds;
  List<String>? lastCheckOutAllowedSiteIds;

  /// Face results the cubit handed to the last online punches.
  FaceCheckResult? lastCheckInFace;
  FaceCheckResult? lastCheckOutFace;

  @override
  Future<SiteMatch> previewNearestSite(
    GeoPoint location, {
    double? accuracy,
    List<String> allowedSiteIds = const [],
  }) async {
    if (failWith != null) throw failWith!;
    final filtered = allowedSiteIds.isEmpty
        ? _sites
        : _sites.where((s) => allowedSiteIds.contains(s.id)).toList();
    if (filtered.where((s) => s.isActive).isEmpty) {
      throw NoActiveSitesException();
    }
    return siteResolve(
      location,
      accuracy: accuracy,
      allowedSiteIds: allowedSiteIds,
    );
  }

  /// Shared with tests: nearest-wins resolution over the fake site list,
  /// using the same rule as production (independent math implementation
  /// so the test does not just re-call the code under test).
  SiteMatch siteResolve(
    GeoPoint location, {
    double? accuracy,
    List<String> allowedSiteIds = const [],
  }) {
    final active = _sites
        .where((s) =>
            s.isActive &&
            (allowedSiteIds.isEmpty || allowedSiteIds.contains(s.id)))
        .toList();
    if (active.isEmpty) {
      throw Exception('No active attendance sites. Contact your admin.');
    }
    SiteModel? nearest;
    var best = double.infinity;
    for (final site in active) {
      final d = _approxMeters(
        site.latitude,
        site.longitude,
        location.latitude,
        location.longitude,
      );
      if (d < best) {
        best = d;
        nearest = site;
      }
    }
    final matched = nearest!;
    // Mirror production resolveNearest: polygon zones report the distance
    // to the zone boundary, not the pin distance.
    final zoneDistance = matched.isPolygonZone
        ? PolygonGeometry.distanceToPolygonMeters(
            LatLng(location.latitude, location.longitude),
            matched.polygon,
          )
        : best;
    return SiteMatch(
      site: matched,
      distanceMeters: zoneDistance,
      accuracyMeters: accuracy,
    );
  }

  /// Equirectangular approximation, accurate enough for short ranges.
  static double _approxMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const metersPerDegree = 111320.0;
    final avgLatRad = ((lat1 + lat2) / 2) * math.pi / 180.0;
    final dx = (lon2 - lon1) * metersPerDegree * math.cos(avgLatRad);
    final dy = (lat2 - lat1) * metersPerDegree;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  Future<SiteMatch> resolveNearestSite(
    GeoPoint location, {
    double? accuracy,
    List<String> allowedSiteIds = const [],
  }) async {
    final match = await previewNearestSite(
      location,
      accuracy: accuracy,
      allowedSiteIds: allowedSiteIds,
    );
    // Mirror production: same typed exceptions and same message text,
    // including the polygon-zone variants.
    final isPolygonZone = match.site.isPolygonZone;
    switch (match.rangeVerdict) {
      case SiteRangeVerdict.boundary:
        if (isPolygonZone) {
          throw SiteBoundaryException.polygon(
            siteName: match.site.name,
            distanceMeters: match.distanceMeters,
            accuracyMeters: match.accuracyMeters,
          );
        }
        throw SiteBoundaryException(
          siteName: match.site.name,
          distanceMeters: match.distanceMeters,
          radiusMeters: match.site.radiusMeters,
          accuracyMeters: match.accuracyMeters,
        );
      case SiteRangeVerdict.outside:
        if (isPolygonZone) {
          throw OutsideSiteRangeException.polygon(
            siteName: match.site.name,
            distanceMeters: match.distanceMeters,
            accuracyMeters: match.accuracyMeters,
          );
        }
        throw OutsideSiteRangeException(
          siteName: match.site.name,
          distanceMeters: match.distanceMeters,
          radiusMeters: match.site.radiusMeters,
          accuracyMeters: match.accuracyMeters,
        );
      case SiteRangeVerdict.inside:
        return match;
    }
  }

  @override
  Future<AttendanceRecord> checkIn({
    required UserModel user,
    XFile? photo,
    required GeoPoint location,
    double? accuracy,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    if (failWith != null) throw failWith!;
    lastCheckInAllowedSiteIds = allowedSiteIds;
    lastCheckInFace = face;
    final match = await resolveNearestSite(
      location,
      accuracy: accuracy,
      allowedSiteIds: allowedSiteIds ?? user.assignedSiteIds,
    );
    AttendanceService.ensureNoDuplicateCheckIn(todayRecord);
    final today = DateTime.now();
    todayRecord = AttendanceRecord(
      id: '${user.uid}_${today.millisecondsSinceEpoch}',
      userId: user.uid,
      userName: user.name,
      department: user.department,
      date: DateTime(today.year, today.month, today.day),
      checkInTime: today,
      checkInLocation: location,
      checkInSiteId: match.site.id,
      checkInSiteName: match.site.name,
      distanceFromOffice: match.distanceMeters,
      checkInVerified: face.verified,
      checkInVerification: AttendanceVerification.fromFace(face),
      status: 'present',
      createdAt: today,
    );
    return todayRecord!;
  }

  @override
  Future<AttendanceRecord> checkOut({
    required UserModel user,
    XFile? photo,
    required GeoPoint location,
    double? accuracy,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    if (failWith != null) throw failWith!;
    lastCheckOutAllowedSiteIds = allowedSiteIds;
    lastCheckOutFace = face;
    final match = await resolveNearestSite(
      location,
      accuracy: accuracy,
      allowedSiteIds: allowedSiteIds ?? user.assignedSiteIds,
    );
    AttendanceService.ensureCanCheckOut(todayRecord);
    todayRecord = todayRecord!.copyWith(
      checkOutTime: DateTime.now(),
      checkOutLocation: location,
      checkOutSiteId: match.site.id,
      checkOutSiteName: match.site.name,
      checkOutVerified: face.verified,
      checkOutVerification: AttendanceVerification.fromFace(face),
    );
    return todayRecord!;
  }

  @override
  Stream<AttendanceRecord?> watchTodayAttendance(String userId) {
    return Stream.value(todayRecord);
  }
}

/// Test-only cubit: bypasses platform permission APIs (unavailable in
/// unit/widget tests) while exercising the real refresh/check-in/out
/// flows with injected fakes.
class TestAttendanceCubit extends AttendanceCubit {
  TestAttendanceCubit({
    required super.attendanceService,
    required super.currentUser,
    super.positionProvider,
    super.trackingService,
    super.autoRespondEnabled,
    ConnectivityProbe? connectivity,
    OfflineCaptureService? captureService,
    OfflineSyncService? syncService,
    AttendanceReviewService? reviewService,
    Stream<List<ConnectivityResult>>? connectivityEvents,
    super.locationTrust,
    Stream<UserModel>? selfProfileStream,
    this.ready = true,
    this.denyMessage = 'Location permission denied in test.',
    this.forceStatus,
  }) : super(
         connectivity:
             connectivity ?? FakeConnectivityProbe.online(),
         captureService: captureService ?? FakeCaptureService(),
         syncService: syncService ?? FakeSyncService(),
         reviewService: reviewService ?? FakeReviewSyncService(),
         connectivityEvents: connectivityEvents ?? const Stream.empty(),
         selfProfileStream: selfProfileStream ?? const Stream.empty(),
       );

  final bool ready;
  final String denyMessage;

  /// When set, forces a terminal location state (e.g. service-disabled
  /// UI paths) instead of the normal ready/deny flow.
  final AttendanceStatus? forceStatus;

  @override
  Future<bool> ensureLocationReady() async {
    if (forceStatus != null) {
      emit(
        state.copyWith(
          status: forceStatus,
          errorMessage: 'Forced $forceStatus in test.',
        ),
      );
      return false;
    }
    if (ready) return true;
    emit(
      state.copyWith(
        status: AttendanceStatus.permissionDenied,
        errorMessage: denyMessage,
      ),
    );
    return false;
  }
}

/// Deterministic connectivity double. Test cubits default to online so
/// existing UI tests keep exercising the online flow regardless of the
/// host platform's interfaces.
class FakeConnectivityProbe implements ConnectivityProbe {
  FakeConnectivityProbe(this.hasInterface);

  FakeConnectivityProbe.online() : hasInterface = true;

  FakeConnectivityProbe.offline() : hasInterface = false;

  final bool hasInterface;

  @override
  Future<bool> hasUsableInterface() async => hasInterface;
}

/// No-op capture double: local summary stays zero and any capture
/// attempt fails loudly (offline tests inject a working fake instead).
/// Keeps widget/unit tests off real SQLite channels by default.
class FakeCaptureService extends OfflineCaptureService {  FakeCaptureService() : super();

  @override
  Future<OfflineLocalSummary> localSummary({required String ownerUid}) async {
    return const OfflineLocalSummary(
      pendingCount: 0,
      hasLocalCheckInToday: false,
    );
  }

  @override
  Future<OfflineCaptureResult> captureCheckIn({
    required UserModel user,
    required Future<Position> Function() readPosition,
    XFile? photo,
    required bool photoRequired,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    throw UnimplementedError('inject a capture fake for offline tests');
  }

  @override
  Future<OfflineCaptureResult> captureCheckOut({
    required UserModel user,
    required Future<Position> Function() readPosition,
    XFile? photo,
    required bool photoRequired,
    required AttendanceRecord? todayRecordEvidence,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    throw UnimplementedError('inject a capture fake for offline tests');
  }
}

/// No-op sync double: reports nothing to do. Sync tests inject a
/// scripted fake instead. Keeps existing cubits off real Firestore.
class FakeSyncService extends OfflineSyncService {
  FakeSyncService({this.result = const SyncBatchResult(ran: true)})
    : super();

  SyncBatchResult result;
  int calls = 0;

  @override
  Future<SyncBatchResult> synchronize({int maxEvents = 20}) async {
    calls++;
    return result;
  }
}

/// No-op review round double. Defaults to zeroed success because the
/// production constructor keeps lazy Firestore/SQLite defaults that
/// must never be touched in a cubit unit test.
class FakeReviewSyncService extends AttendanceReviewService {
  FakeReviewSyncService() : super();

  int calls = 0;
  List<String> owners = [];

  @override
  Future<AttendanceReviewSyncResult> syncFor({
    required String ownerUid,
  }) async {
    calls++;
    owners.add(ownerUid);
    return const AttendanceReviewSyncResult(
      submitted: 0,
      alreadySubmitted: 0,
      decided: 0,
      failures: [],
    );
  }
}
