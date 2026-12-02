import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/auth/model/user_model.dart';

/// Service handling on-demand location requests.
///
/// One live document per employee (`location_requests/{userId}`),
/// overwritten — never a history collection. Every write is tied to an
/// explicit user action (request / response / expire); no polling, no
/// background writes, no continuous tracking.
///
/// Follows existing service conventions: constructor injection, lazy
/// Firestore default (test seam), AppException mapping, no UI deps.
class TrackingService {
  // Nullable override + lazy default (same seam as other services).
  final FirebaseFirestore? _firestoreOverride;

  TrackingService({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  DocumentReference _doc(String employeeId) => _firestore
      .companyCollection(AppConstants.locationRequestsCollection)
      .doc(employeeId);

  /// One-shot read of an employee's live request (null when none).
  Future<LocationRequest?> getRequest(String employeeId) async {
    try {
      final snap = await _doc(employeeId).get();
      if (!snap.exists) return null;
      return LocationRequest.fromFirestore(snap);
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to load location request. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Single-document stream. Used by the employee auto-responder and by
  /// short-lived admin watches (cancelled on response/timeout) — never
  /// for mass listening.
  Stream<LocationRequest?> watchRequest(String employeeId) {
    try {
      return _doc(employeeId)
          .snapshots()
          .map((snap) {
            if (!snap.exists) return null;
            return LocationRequest.fromFirestore(snap);
          })
          .handleError(
            (e) => throw AppException(
              message:
                  'Failed to watch location request. ${friendlyErrorMessage(e)}',
              originalException: e,
            ),
          );
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to watch location request. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Create (or safely refresh) a pending request for [employeeId].
  ///
  /// Overwrites the single live document, clearing any stale response so
  /// an old answer is never shown as the current one. Refreshing an
  /// existing pending request is intentional (no duplicates possible by
  /// construction); the response transaction keys on `requestedAt`, so a
  /// refresh can never accept a response meant for the previous request.
  ///
  /// Client-side authorization mirror (rules enforce authoritatively):
  /// admins may request anyone; managers only their own department.
  Future<void> requestLocation({
    required String employeeId,
    required String targetDepartment,
    required UserModel requester,
  }) async {
    checkStaffAllowed(requester: requester, targetDepartment: targetDepartment);
    try {
      await _doc(employeeId).set({
        'requestedBy': requester.uid,
        'requestedAt': FieldValue.serverTimestamp(),
        'status': LocationRequest.pending,
        'lastKnownLocation': null,
        'respondedAt': null,
      });
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }

  /// Record the employee's response. Returns true when this call's
  /// response was accepted, false when there was nothing to respond to
  /// (already responded/expired/missing, or superseded by a refresh).
  ///
  /// Transactional + identity-keyed: concurrent or repeated callbacks
  /// (reconnect, restart, duplicate snapshot) can never produce two
  /// accepted responses for one request.
  Future<bool> respondToRequest({
    required String employeeId,
    required DateTime requestedAtKey,
    required GeoPoint location,
  }) async {
    try {
      return await _firestore.runTransaction((transaction) async {
        final snap = await transaction.get(_doc(employeeId));
        if (!snap.exists) return false;
        final data = snap.data() as Map<String, dynamic>? ?? {};
        if (data['status'] != LocationRequest.pending) return false;
        final requestedAt = (data['requestedAt'] as Timestamp?)?.toDate();
        if (requestedAt == null ||
            requestedAt.millisecondsSinceEpoch !=
                requestedAtKey.millisecondsSinceEpoch) {
          return false;
        }
        transaction.update(_doc(employeeId), {
          'lastKnownLocation': location,
          'respondedAt': FieldValue.serverTimestamp(),
          'status': LocationRequest.responded,
        });
        return true;
      });
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }

  /// Explicitly expire a still-pending request. Returns true when the
  /// transition happened. No timers, no background jobs: expiry is an
  /// explicit staff action (staleness is otherwise display-only).
  Future<bool> expireRequest({
    required String employeeId,
    required String targetDepartment,
    required UserModel requester,
  }) async {
    checkStaffAllowed(requester: requester, targetDepartment: targetDepartment);
    try {
      return await _firestore.runTransaction((transaction) async {
        final ref = _doc(employeeId);
        final snap = await transaction.get(ref);
        if (!snap.exists) return false;
        final data = snap.data() as Map<String, dynamic>? ?? {};
        if (data['status'] != LocationRequest.pending) return false;
        transaction.update(ref, {'status': LocationRequest.expired});
        return true;
      });
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }

  /// Nearest active site to [location], so an answered tracking request
  /// can be drawn with the same geofence and inside/outside verdict the
  /// check-in result map shows.
  ///
  /// Display-only: never authoritative for any action. Returns null when
  /// the company has no active site — there is then nothing to measure
  /// the fix against and the map simply shows the position.
  Future<SiteMatch?> previewNearestSite(GeoPoint location) async {
    try {
      final sites = await SiteService(
        firestore: _firestore,
      ).getSites(activeOnly: true);
      return SiteService.resolveNearest(
        latitude: location.latitude,
        longitude: location.longitude,
        sites: sites,
      );
    } on NoActiveSitesException {
      return null;
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message:
            'Failed to resolve the nearest site. '
            '${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Client-side mirror of the rules: admins manage anyone, managers
  /// their own department only. Rules enforce authoritatively. Pure and
  /// unit-testable.
  static void checkStaffAllowed({
    required UserModel requester,
    required String targetDepartment,
  }) {
    if (requester.isAdmin) return;
    if (requester.isManager &&
        targetDepartment.isNotEmpty &&
        targetDepartment == requester.department) {
      return;
    }
    throw AppException(
      message: 'You are not allowed to request this employee.',
    );
  }
}
