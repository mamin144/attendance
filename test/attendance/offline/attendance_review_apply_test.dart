// Pure planning tests for apply-on-approval (P7-Review.1).
//
// [ReviewApplyPlanner] is Firestore-free on purpose: these tests pin the
// decision table (create / checkout / conflict / no-check-in) and the
// EXACT official field sets the Rules allow on the approval branches.
// Changing a field name or key set here without mirroring it in
// `firestore.rules` (and vice versa) fails these tests.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/offline/attendance_review_apply.dart';
import 'package:attendance/features/attendance/offline/attendance_review_request.dart';
import 'package:attendance/features/attendance/offline/attendance_tx_store.dart';
import 'package:attendance/features/attendance/offline/offline_tx.dart';

void main() {
  const dayBucketMs = 1791604800000; // 2026-10-10 12:00 UTC (any fixed instant)
  const eventTimeMs = dayBucketMs + 9 * 3600 * 1000;

  AttendanceReviewRequest request({
    String kind = 'in',
    String eventId = 'evt-apply-1',
    String ownerUid = 'emp-1',
    String serverDocId = 'emp-1_1791604800000',
  }) =>
      AttendanceReviewRequest(
        eventId: eventId,
        ownerUid: ownerUid,
        ownerName: 'Sara',
        department: 'HR',
        kind: kind,
        serverDocId: serverDocId,
        dayBucket: DateTime.fromMillisecondsSinceEpoch(dayBucketMs),
        deviceEventTime: DateTime.fromMillisecondsSinceEpoch(eventTimeMs),
        latitude: 30.05,
        longitude: 31.24,
        siteId: 'site-a',
        siteName: 'HQ',
        siteRadiusMeters: 100,
        photoUrl: null,
        reviewReason: 'Outside geofence',
        attempts: 2,
      );

  /// An accepted check-in record exactly as the offline sync would have
  /// written it (mirroring checkInFields).
  ServerDayDoc checkedInDoc({
    String ownerUid = 'emp-1',
    String eventId = 'evt-online-0',
  }) =>
      ServerDayDoc(
        userId: ownerUid,
        dateMs: dayBucketMs,
        checkInTimeMs: dayBucketMs + 8 * 3600 * 1000,
        checkOutTimeMs: null,
        deviceCheckInEventId: eventId,
        deviceCheckOutEventId: null,
        deviceEventTimeMs: dayBucketMs + 8 * 3600 * 1000,
        deviceCheckOutTimeMs: null,
        checkInLat: 30.05,
        checkInLng: 31.24,
        checkInSiteId: 'site-a',
        checkInSiteName: 'HQ',
      );

  group('ReviewApplyPlanner.toPendingCheckIn/toPendingCheckOut', () {
    test('copies the frozen evidence 1:1 with millisecond conversion', () {
      final pending = ReviewApplyPlanner.toPendingCheckIn(request());
      expect(pending.eventId, 'evt-apply-1');
      expect(pending.ownerUid, 'emp-1');
      expect(pending.userName, 'Sara');
      expect(pending.department, 'HR');
      expect(pending.dayBucketMs, dayBucketMs);
      expect(pending.eventTimeMs, eventTimeMs);
      expect(pending.latitude, 30.05);
      expect(pending.longitude, 31.24);
      expect(pending.photoUrl, isNull);
      expect(pending.siteId, 'site-a');
      expect(pending.siteName, 'HQ');

      final out = ReviewApplyPlanner.toPendingCheckOut(
        request(kind: 'out'),
      );
      expect(out.eventId, 'evt-apply-1');
      expect(out.ownerUid, 'emp-1');
      expect(out.eventTimeMs, eventTimeMs);
      expect(out.siteName, 'HQ');
    });
  });

  group('ReviewApplyPlanner.plan (check-in approval)', () {
    test('absent official record -> create with the exact key set', () {
      final plan = ReviewApplyPlanner.plan(
        kind: 'in',
        request: request(),
        adminUid: 'admin-9',
        existing: null,
      );
      expect(plan.action, ReviewApplyAction.createOfficialRecord);
      expect(plan.applies, isTrue);

      final fields = plan.attendanceFields!;
      // Exactly the offline create keys plus the two approved audit keys.
      final offlineKeys =
          FirestoreAttendanceTxStore.checkInFields(
            ReviewApplyPlanner.toPendingCheckIn(request()),
          ).keys.toSet();
      expect(fields.keys.toSet(), offlineKeys..addAll(const {
        ReviewApplyAuditFields.fCheckInApprovedBy,
        ReviewApplyAuditFields.fCheckInApprovedAt,
      }));

      // Endorsement, never edits: every historical value is the device
      // claim; only the decision attribution is the admin's.
      expect(fields['userId'], 'emp-1');
      expect(fields['userName'], 'Sara');
      expect(fields['department'], 'HR');
      expect(
        (fields['date'] as Timestamp).millisecondsSinceEpoch,
        dayBucketMs,
      );
      expect(
        (fields['checkInTime'] as Timestamp).millisecondsSinceEpoch,
        eventTimeMs,
      );
      expect(
        (fields['deviceEventTime'] as Timestamp).millisecondsSinceEpoch,
        eventTimeMs,
      );
      expect(fields['deviceCheckInEventId'], 'evt-apply-1');
      expect(fields['checkInSiteId'], 'site-a');
      expect(fields['checkInSiteName'], 'HQ');
      expect(fields['checkInVerified'], isFalse);
      expect(fields['checkOutVerified'], isFalse);
      expect(fields['checkOutTime'], isNull);
      expect(fields['origin'], 'offline');
      expect(fields['checkInApprovedBy'], 'admin-9');
      expect(fields['checkInApprovedAt'], FieldValue.serverTimestamp());
      expect(fields['createdAt'], FieldValue.serverTimestamp());
    });

    test('identical event already accepted -> conflict, nothing written',
        () {
      final plan = ReviewApplyPlanner.plan(
        kind: 'in',
        request: request(),
        adminUid: 'admin-9',
        existing: checkedInDoc(eventId: 'evt-apply-1'),
      );
      expect(plan.action, ReviewApplyAction.conflictExisting);
      expect(plan.attendanceFields, isNull);
      expect(plan.applies, isFalse);
    });

    test('a different accepted record exists -> conflict, nothing written',
        () {
      final plan = ReviewApplyPlanner.plan(
        kind: 'in',
        request: request(),
        adminUid: 'admin-9',
        existing: checkedInDoc(eventId: 'evt-online-0'),
      );
      expect(plan.action, ReviewApplyAction.conflictExisting);
      expect(plan.attendanceFields, isNull);
    });
  });

  group('ReviewApplyPlanner.plan (check-out approval)', () {
    test('open record with accepted check-in -> checkout with exact keys',
        () {
      final plan = ReviewApplyPlanner.plan(
        kind: 'out',
        request: request(kind: 'out'),
        adminUid: 'admin-9',
        existing: checkedInDoc(),
      );
      expect(plan.action, ReviewApplyAction.updateOfficialCheckout);
      expect(plan.applies, isTrue);

      final fields = plan.attendanceFields!;
      final offlineKeys =
          FirestoreAttendanceTxStore.checkOutFields(
            ReviewApplyPlanner.toPendingCheckOut(request(kind: 'out')),
          ).keys.toSet();
      expect(fields.keys.toSet(), offlineKeys..addAll(const {
        ReviewApplyAuditFields.fCheckOutApprovedBy,
        ReviewApplyAuditFields.fCheckOutApprovedAt,
      }));
      // Checkout keys only: frozen history can never move.
      expect(fields.containsKey('checkInTime'), isFalse);
      expect(fields.containsKey('date'), isFalse);
      expect(fields.containsKey('createdAt'), isFalse);
      expect(
        (fields['checkOutTime'] as Timestamp).millisecondsSinceEpoch,
        eventTimeMs,
      );
      expect(
        (fields['deviceCheckOutTime'] as Timestamp).millisecondsSinceEpoch,
        eventTimeMs,
      );
      expect(fields['deviceCheckOutEventId'], 'evt-apply-1');
      expect(fields['checkOutVerified'], isFalse);
      expect(fields['checkOutApprovedBy'], 'admin-9');
      expect(fields['checkOutApprovedAt'], FieldValue.serverTimestamp());
    });

    test('missing official record -> conflictNoCheckIn, nothing written',
        () {
      final plan = ReviewApplyPlanner.plan(
        kind: 'out',
        request: request(kind: 'out'),
        adminUid: 'admin-9',
        existing: null,
      );
      expect(plan.action, ReviewApplyAction.conflictNoCheckIn);
      expect(plan.attendanceFields, isNull);
      expect(plan.applies, isFalse);
    });

    test('record without an accepted check-in -> conflictNoCheckIn', () {
      final plan = ReviewApplyPlanner.plan(
        kind: 'out',
        request: request(kind: 'out'),
        adminUid: 'admin-9',
        existing: ServerDayDoc(
          userId: 'emp-1',
          dateMs: dayBucketMs,
        ),
      );
      expect(plan.action, ReviewApplyAction.conflictNoCheckIn);
      expect(plan.attendanceFields, isNull);
    });

    test('event time before the accepted check-in -> conflict', () {
      final plan = ReviewApplyPlanner.plan(
        kind: 'out',
        request: request(kind: 'out'),
        adminUid: 'admin-9',
        existing: checkedInDoc(),
      );
      // request eventTime (9:00) vs check-in (8:00): fine. Repeat with an
      // event BEFORE the check-in to pin the conflict.
      final early = ReviewApplyPlanner.plan(
        kind: 'out',
        request: request(
          kind: 'out',
          eventId: 'evt-early',
        ),
        adminUid: 'admin-9',
        existing: ServerDayDoc(
          userId: 'emp-1',
          dateMs: dayBucketMs,
          checkInTimeMs: eventTimeMs + 3600 * 1000,
          deviceCheckInEventId: 'evt-online-0',
          deviceEventTimeMs: eventTimeMs + 3600 * 1000,
          checkInLat: 30.05,
          checkInLng: 31.24,
          checkInSiteId: 'site-a',
          checkInSiteName: 'HQ',
        ),
      );
      expect(plan.action, ReviewApplyAction.updateOfficialCheckout);
      expect(early.action, ReviewApplyAction.conflictExisting);
      expect(early.attendanceFields, isNull);
    });

    test('checkout already accepted (same or other event) -> conflict', () {
      final accepted = checkedInDoc();
      final planSame = ReviewApplyPlanner.plan(
        kind: 'out',
        request: request(kind: 'out'),
        adminUid: 'admin-9',
        existing: ServerDayDoc(
          userId: accepted.userId,
          dateMs: accepted.dateMs,
          checkInTimeMs: accepted.checkInTimeMs,
          checkOutTimeMs: eventTimeMs,
          deviceCheckInEventId: accepted.deviceCheckInEventId,
          deviceCheckOutEventId: 'evt-apply-1',
          deviceEventTimeMs: accepted.deviceEventTimeMs,
          deviceCheckOutTimeMs: eventTimeMs,
          checkInLat: 30.05,
          checkInLng: 31.24,
          checkInSiteId: 'site-a',
          checkInSiteName: 'HQ',
          checkOutLat: 30.05,
          checkOutLng: 31.24,
          checkOutSiteId: 'site-a',
          checkOutSiteName: 'HQ',
        ),
      );
      final planOther = ReviewApplyPlanner.plan(
        kind: 'out',
        request: request(kind: 'out'),
        adminUid: 'admin-9',
        existing: ServerDayDoc(
          userId: accepted.userId,
          dateMs: accepted.dateMs,
          checkInTimeMs: accepted.checkInTimeMs,
          checkOutTimeMs: eventTimeMs,
          deviceCheckInEventId: accepted.deviceCheckInEventId,
          deviceCheckOutEventId: 'evt-other',
          deviceEventTimeMs: accepted.deviceEventTimeMs,
          deviceCheckOutTimeMs: eventTimeMs,
          checkInLat: 30.05,
          checkInLng: 31.24,
          checkInSiteId: 'site-a',
          checkInSiteName: 'HQ',
        ),
      );
      expect(planSame.action, ReviewApplyAction.conflictExisting);
      expect(planOther.action, ReviewApplyAction.conflictExisting);
      expect(planSame.attendanceFields, isNull);
      expect(planOther.attendanceFields, isNull);
    });
  });

  test('unknown kind is rejected up front', () {
    expect(
      () => ReviewApplyPlanner.plan(
        kind: 'inout',
        request: request(),
        adminUid: 'admin-9',
        existing: null,
      ),
      throwsArgumentError,
    );
  });
}
