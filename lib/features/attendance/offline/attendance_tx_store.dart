import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/update/client_build.dart';
import 'package:attendance/features/attendance/offline/offline_tx.dart';

/// Failure kinds for transaction-store operations. Only two exist by
/// design: permanent authorization refusal vs transient transport
/// trouble (network, timeout, ambiguous commit). Conflicts are NOT
/// thrown — the decider reports them as data.
enum TxStoreFailure { denied, transient }

class TxStoreException implements Exception {
  final TxStoreFailure kind;
  final Object? cause;

  const TxStoreException(this.kind, [this.cause]);

  @override
  String toString() => 'TxStoreException($kind, $cause)';
}

/// Outcome of one transactional upload attempt.
enum TxUploadOutcome {
  /// A genuine first-time write committed.
  written,

  /// Prior identical acceptance verified; nothing was rewritten.
  alreadyAccepted,

  /// Real conflict / invalid relationship; caller marks needs_review.
  conflict,

  /// No accepted prior check-in (checkout only).
  noCheckIn,
}

/// Firestore transaction runner for offline sync (P3).
///
/// The transaction callback is side-effect free: exactly one read,
/// then the pure [OfflineTxDecider], then at most one conditional
/// write. Permission-denied surfaces as [TxStoreFailure.denied];
/// transport/timeout trouble as [TxStoreFailure.transient] (an
/// ambiguous commit included: the next run re-reads and converges).
abstract class AttendanceTxStore {
  Future<TxUploadOutcome> runCheckIn({
    required String docId,
    required String companyId,
    required PendingCheckIn event,
  });

  Future<TxUploadOutcome> runCheckOut({
    required String docId,
    required String companyId,
    required PendingCheckOut event,
  });
}

Timestamp _ts(int ms) => Timestamp.fromMillisecondsSinceEpoch(ms);

/// Production implementation over Cloud Firestore transactions.
class FirestoreAttendanceTxStore implements AttendanceTxStore {
  final FirebaseFirestore firestore;

  FirestoreAttendanceTxStore({FirebaseFirestore? firestore})
    : firestore = firestore ?? FirebaseFirestore.instance;

  /// The attendance collection of the company the EVENT belongs to
  /// (never the active scope: an owner may have switched since).
  CollectionReference _attendance(String companyId) => firestore
      .companyCollectionFor(companyId, AppConstants.attendanceCollection);

  static bool _isDenied(Object e) {
    final text = e.toString().toLowerCase();
    return text.contains('permission-denied') ||
        text.contains('permission denied') ||
        text.contains('missing or insufficient');
  }

  /// Field map for an offline check-in create. Event times are explicit
  /// device claims (validated by the rules window); only `createdAt`
  /// is the server receipt stamp.
  ///
  /// Verification honesty: no face check runs offline (no credentials
  /// configured; GPS acceptance is not face verification and a stored
  /// photo URL is evidence, not proof), so both verified flags are
  /// false. The model defines these fields as "face verification
  /// passed"; nothing downstream filters on them (reports count
  /// present/late/hours only), and the online GPS-only posture is
  /// intentionally left untouched.
  static Map<String, Object?> checkInFields(PendingCheckIn event) {
    return {
      'userId': event.ownerUid,
      'userName': event.userName,
      'department': event.department,
      'date': _ts(event.dayBucketMs),
      'checkInTime': _ts(event.eventTimeMs),
      'checkOutTime': null,
      'checkInLocation': GeoPoint(event.latitude, event.longitude),
      'checkOutLocation': null,
      'checkInPhotoUrl': event.photoUrl,
      'checkOutPhotoUrl': null,
      'checkInSiteId': event.siteId,
      'checkInSiteName': event.siteName,
      'checkOutSiteId': null,
      'checkOutSiteName': null,
      'status': 'present',
      // True only for a real on-device face match taken at capture
      // (rules: faceFieldsOk, decision D-01).
      'checkInVerified': event.face.verified,
      'checkInFaceMethod': event.face.method,
      'checkInFaceScore': event.face.score,
      'checkOutVerified': false,
      'createdAt': FieldValue.serverTimestamp(),
      'origin': 'offline',
      'deviceCheckInEventId': event.eventId,
      'deviceEventTime': _ts(event.eventTimeMs),
      'deviceCheckOutEventId': null,
      'deviceCheckOutTime': null,
      // The build that UPLOADS the event (not the one that captured it):
      // the rules floor is about which code writes to the server now.
      'checkInClientBuild': ClientBuild.value,
    };
  }

  /// Field map for an offline check-out update: checkout keys only, so
  /// frozen history (checkInTime, date, createdAt, markers) can never
  /// move through this write.
  static Map<String, Object?> checkOutFields(PendingCheckOut event) {
    return {
      'checkOutTime': _ts(event.eventTimeMs),
      'checkOutLocation': GeoPoint(event.latitude, event.longitude),
      'checkOutPhotoUrl': event.photoUrl,
      'checkOutSiteId': event.siteId,
      'checkOutSiteName': event.siteName,
      'checkOutVerified': event.face.verified,
      'checkOutFaceMethod': event.face.method,
      'checkOutFaceScore': event.face.score,
      'deviceCheckOutEventId': event.eventId,
      'deviceCheckOutTime': _ts(event.eventTimeMs),
      'checkOutClientBuild': ClientBuild.value,
    };
  }

  /// Reads a stored document snapshot into the normalized decider form.
  /// Public so deterministic fakes share the exact conversion.
  static ServerDayDoc? readDoc(DocumentSnapshot snap) {
    if (!snap.exists) return null;
    final data = snap.data() as Map<String, dynamic>?;
    if (data == null) return null;
    int? ms(Object? v) => (v is Timestamp) ? v.millisecondsSinceEpoch : null;
    GeoPoint? geo(Object? v) => (v is GeoPoint) ? v : null;
    return ServerDayDoc(
      userId: (data['userId'] as String?) ?? '',
      dateMs: ms(data['date']) ?? 0,
      checkInTimeMs: ms(data['checkInTime']),
      checkOutTimeMs: ms(data['checkOutTime']),
      deviceCheckInEventId: data['deviceCheckInEventId'] as String?,
      deviceCheckOutEventId: data['deviceCheckOutEventId'] as String?,
      deviceEventTimeMs: ms(data['deviceEventTime']),
      deviceCheckOutTimeMs: ms(data['deviceCheckOutTime']),
      checkInLat: geo(data['checkInLocation'])?.latitude,
      checkInLng: geo(data['checkInLocation'])?.longitude,
      checkInSiteId: data['checkInSiteId'] as String?,
      checkInSiteName: data['checkInSiteName'] as String?,
      checkOutLat: geo(data['checkOutLocation'])?.latitude,
      checkOutLng: geo(data['checkOutLocation'])?.longitude,
      checkOutSiteId: data['checkOutSiteId'] as String?,
      checkOutSiteName: data['checkOutSiteName'] as String?,
    );
  }

  @override
  Future<TxUploadOutcome> runCheckIn({
    required String docId,
    required String companyId,
    required PendingCheckIn event,
  }) async {
    final ref = _attendance(companyId).doc(docId);
    try {
      return await firestore.runTransaction<TxUploadOutcome>((tx) async {
        final existing = readDoc(await tx.get(ref));
        switch (OfflineTxDecider.decideCheckIn(
          event: event,
          existing: existing,
        )) {
          case OfflineTxAction.create:
            tx.set(ref, checkInFields(event));
            return TxUploadOutcome.written;
          case OfflineTxAction.alreadyAccepted:
            return TxUploadOutcome.alreadyAccepted;
          case OfflineTxAction.conflict:
          case OfflineTxAction.checkout:
          case OfflineTxAction.checkoutAlreadyAccepted:
          case OfflineTxAction.noCheckIn:
            return TxUploadOutcome.conflict;
        }
      });
    } on TxStoreException {
      rethrow;
    } catch (e) {
      throw TxStoreException(
        _isDenied(e) ? TxStoreFailure.denied : TxStoreFailure.transient,
        e,
      );
    }
  }

  @override
  Future<TxUploadOutcome> runCheckOut({
    required String docId,
    required String companyId,
    required PendingCheckOut event,
  }) async {
    final ref = _attendance(companyId).doc(docId);
    try {
      return await firestore.runTransaction<TxUploadOutcome>((tx) async {
        final existing = readDoc(await tx.get(ref));
        switch (OfflineTxDecider.decideCheckOut(
          event: event,
          existing: existing,
        )) {
          case OfflineTxAction.checkout:
            tx.update(ref, checkOutFields(event));
            return TxUploadOutcome.written;
          case OfflineTxAction.checkoutAlreadyAccepted:
            return TxUploadOutcome.alreadyAccepted;
          case OfflineTxAction.noCheckIn:
            return TxUploadOutcome.noCheckIn;
          case OfflineTxAction.create:
          case OfflineTxAction.alreadyAccepted:
          case OfflineTxAction.conflict:
            return TxUploadOutcome.conflict;
        }
      });
    } on TxStoreException {
      rethrow;
    } catch (e) {
      throw TxStoreException(
        _isDenied(e) ? TxStoreFailure.denied : TxStoreFailure.transient,
        e,
      );
    }
  }
}
