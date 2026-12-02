import 'package:attendance/core/company/company_scope.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/overtime/model/overtime_session.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';

/// Service handling overtime session CRUD + approval flow.
/// Mirrors attendance: start/end punches capture GPS + nearest site.
class OvertimeService {
  final FirebaseFirestore? _firestoreOverride;
  final SiteService _siteService;
  OvertimeService({FirebaseFirestore? firestore, SiteService? siteService})
      : _firestoreOverride = firestore,
        _siteService = siteService ?? SiteService();

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  SiteService get siteService => _siteService;

  Stream<List<OvertimeSession>> watchForUser(String userId) {
    return _firestore
        .companyCollection('overtime_sessions')
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((s) {
          final list = s.docs.map(OvertimeSession.fromFirestore).toList();
          list.sort((a, b) => b.startTime.compareTo(a.startTime));
          return list;
        });
  }

  Stream<List<OvertimeSession>> watchAll() {
    return _firestore
        .companyCollection('overtime_sessions')
        .snapshots()
        .map((s) {
          final list = s.docs.map(OvertimeSession.fromFirestore).toList();
          list.sort((a, b) => b.startTime.compareTo(a.startTime));
          return list;
        });
  }

  /// Preview resolution for display: nearest active site regardless of
  /// radius (never throws for out-of-range). Throws only when no active
  /// site exists.
  Future<SiteMatch> resolveSite(Position pos) async {
    final sites = await _siteService.getSites(activeOnly: true);
    return SiteService.resolveNearest(
      latitude: pos.latitude,
      longitude: pos.longitude,
      sites: sites,
      accuracyMeters: pos.accuracy,
    );
  }

  /// Start an overtime session: creates a doc with startTime + location + site,
  /// status = in_progress.
  Future<OvertimeSession> start({
    required UserModel user,
    required Position position,
    SiteMatch? site,
    required String reason,
  }) async {
    final now = DateTime.now();
    final doc = _firestore.companyCollection('overtime_sessions').doc();
    final session = OvertimeSession(
      id: doc.id,
      userId: user.uid,
      userName: user.name,
      department: user.department,
      date: DateTime(now.year, now.month, now.day),
      startTime: now,
      hours: 0,
      reason: reason,
      status: OvertimeStatus.inProgress,
      startLocation: GeoPoint(position.latitude, position.longitude),
      startSiteName: site?.site.name,
      createdAt: now,
    );
    await doc.set({
      ...session.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'startTime': FieldValue.serverTimestamp(),
    });
    return session;
  }

  /// End an overtime session: sets endTime + hours + end location/site,
  /// status becomes pending (submitted for approval).
  Future<OvertimeSession> end({
    required OvertimeSession session,
    required Position position,
    SiteMatch? site,
  }) async {
    final now = DateTime.now();
    final hours = now.difference(session.startTime).inMinutes / 60.0;
    await _firestore.companyCollection('overtime_sessions').doc(session.id).update({
      'endTime': FieldValue.serverTimestamp(),
      'hours': hours < 0 ? 0 : hours,
      'status': OvertimeStatus.pending,
      'endLocation': GeoPoint(position.latitude, position.longitude),
      'endSiteName': site?.site.name,
    });
    return session.copyWith(
      endTime: now,
      hours: hours < 0 ? 0 : hours,
      status: OvertimeStatus.pending,
      endLocation: GeoPoint(position.latitude, position.longitude),
      endSiteName: site?.site.name,
    );
  }

  Future<void> review({
    required String id,
    required String reviewerUid,
    required String status,
    String? note,
  }) async {
    await _firestore.companyCollection('overtime_sessions').doc(id).update({
      'status': status,
      'reviewedBy': reviewerUid,
      'reviewedAt': FieldValue.serverTimestamp(),
      'reviewNote': note,
    });
  }
}