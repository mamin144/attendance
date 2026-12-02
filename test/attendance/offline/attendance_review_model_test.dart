import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/offline/attendance_review_request.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';

/// P7-review model tests: pure, no Firestore, no SQLite.
///
/// These pin the three invariants the whole review workflow rests on:
/// 1. The document id IS the immutable local event id (never regenerated,
///    so a retry can never create a second document).
/// 2. A verdict is one-way: decided rows never revert, never get
///    overwritten by a later conflicting read.
/// 3. The client payload never claims `status` or `requestedAt` — the
///    Rules demand exactly the evidence key set plus server-stamped
///    fields the client is not allowed to supply.
void main() {
  OfflineEvent reviewEvent({
    String ownerUid = 'emp-1',
    String eventId = 'evt-0001',
    DateTime? eventTime,
    int attempts = 3,
    String reason = 'Outside geofence at capture time',
  }) {
    final t = eventTime ?? DateTime(2026, 10, 5, 9, 30);
    final base = OfflineEvent.createCheckIn(
      ownerUid: ownerUid,
      eventTime: t,
      latitude: 30.0507,
      longitude: 31.2489,
      accuracy: 12.0,
      siteId: 'site-a',
      siteName: 'HQ',
      siteLatitude: 30.0507,
      siteLongitude: 31.2489,
      siteRadiusMeters: 100.0,
      siteCachedAtMs: 1000,
      deviceId: 'android:abc123',
      userName: 'Sara',
      department: 'HR',
      eventId: eventId,
      siteCacheStale: true,
    );
    return base.copyWith(
      status: OfflineEventStatus.needsReview,
      attempts: attempts,
      reviewReason: reason,
    );
  }

  group('OfflineEvent admin verdict (one-way invariant)', () {
    test('withAdminDecision applies once and survives a map round-trip',
        () async {
      final row = reviewEvent();
      expect(row.adminDecision, isNull);

      final decided = row.withAdminDecision(
        OfflineAdminDecision.approved,
        decidedBy: 'admin-9',
        decidedAtMs: 1790000000123,
      );

      expect(decided.adminDecision, OfflineAdminDecision.approved);
      expect(decided.adminDecidedBy, 'admin-9');
      expect(decided.adminDecidedAtMs, 1790000000123);
      // The verdict never changes the row's own lifecycle status.
      expect(decided.status, OfflineEventStatus.needsReview);
      // The immutable evidence must survive the copy untouched.
      expect(decided.siteCacheStale, isTrue);
      expect(decided.eventId, row.eventId);

      final back = OfflineEvent.fromMap(decided.toMap());
      expect(back.adminDecision, OfflineAdminDecision.approved);
      expect(back.adminDecidedBy, 'admin-9');
      expect(back.adminDecidedAtMs, 1790000000123);
      expect(back.siteCacheStale, isTrue);
    });

    test('a second, conflicting verdict is ignored — never reverts', () {
      final approved = reviewEvent().withAdminDecision(
        OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );

      final second = approved.withAdminDecision(
        OfflineAdminDecision.rejected,
        decidedBy: 'admin-2',
        decidedAtMs: 2000,
      );

      expect(second, same(approved));
      expect(second.adminDecision, OfflineAdminDecision.approved);
      expect(second.adminDecidedBy, 'admin-1');
      expect(second.adminDecidedAtMs, 1000);
    });

    test('the already-decided check runs before any field validation', () {
      // Documented ordering: a decided row is returned as-is even when
      // the incoming verdict carries an empty decider, so a stale replay
      // can never re-enter validation and throw.
      final approved = reviewEvent().withAdminDecision(
        OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );
      expect(
        () => approved.withAdminDecision(
          OfflineAdminDecision.rejected,
          decidedBy: '   ',
          decidedAtMs: 0,
        ),
        returnsNormally,
      );
    });

    test('an undecided row refuses an empty decider', () {
      expect(
        () => reviewEvent().withAdminDecision(
          OfflineAdminDecision.rejected,
          decidedBy: '   ',
          decidedAtMs: 1000,
        ),
        throwsArgumentError,
      );
    });

    test('withReviewRequestSubmittedAt only ever moves forward', () {
      final row = reviewEvent();

      final stamped = row.withReviewRequestSubmittedAt(5000);
      expect(stamped.reviewRequestSubmittedAtMs, 5000);

      // A stale (earlier) replay cannot pull the stamp backwards.
      expect(
        stamped.withReviewRequestSubmittedAt(4000),
        same(stamped),
      );
      // Equal is a no-op too: nothing about the submission changed.
      expect(
        stamped.withReviewRequestSubmittedAt(5000),
        same(stamped),
      );
      // A genuinely later receipt advances it.
      expect(
        stamped.withReviewRequestSubmittedAt(9000).reviewRequestSubmittedAtMs,
        9000,
      );
      // First stamp on an unstamped row.
      expect(row.reviewRequestSubmittedAtMs, isNull);
    });

    test('copyWith keeps the frozen siteCacheStale evidence', () {
      // Regression: siteCacheStale used to default to false on every
      // copy, silently erasing the stale-cache flag on a status change.
      final row = reviewEvent();
      expect(row.siteCacheStale, isTrue);

      final rescoped = row.copyWith(
        status: OfflineEventStatus.pending,
        attempts: row.attempts + 1,
        lastError: 'denied',
        reviewReason: row.reviewReason,
        syncedAtMs: 123,
      );
      expect(rescoped.siteCacheStale, isTrue);
      expect(rescoped.copyWith().siteCacheStale, isTrue);
    });

    test('isReviewCandidate tracks needs_review and nothing else', () {
      expect(reviewEvent().isReviewCandidate, isTrue);
      expect(
        reviewEvent().copyWith(status: OfflineEventStatus.pending).isReviewCandidate,
        isFalse,
      );
      expect(
        reviewEvent().copyWith(status: OfflineEventStatus.synced).isReviewCandidate,
        isFalse,
      );
      expect(
        reviewEvent().copyWith(status: OfflineEventStatus.discarded).isReviewCandidate,
        isFalse,
      );
    });

    test('a decided row still reports itself as a review candidate', () {
      // Deciding changes the verdict column, never the status: the row
      // stays in the review bucket so its evidence remains visible.
      final decided = reviewEvent().withAdminDecision(
        OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 10,
      );
      expect(decided.isReviewCandidate, isTrue);
    });
  });

  group('AttendanceReviewRequest.fromEvent', () {
    test('uses the immutable event id — never regenerated', () {
      final a = AttendanceReviewRequest.fromEvent(
        reviewEvent(eventId: 'evt-frozen-42'),
      );
      final b = AttendanceReviewRequest.fromEvent(
        reviewEvent(eventId: 'evt-frozen-42'),
      );

      expect(a.eventId, 'evt-frozen-42');
      expect(b.eventId, a.eventId, reason: 'a retry must map to one doc');
      expect(a, b, reason: 'deterministic payload for the same event');
    });

    test('rejects an event with no review reason', () {
      expect(
        () => AttendanceReviewRequest.fromEvent(
          reviewEvent().copyWith(reviewReason: ''),
        ),
        throwsArgumentError,
      );
    });

    test('rejects an empty event id', () {
      expect(
        () => AttendanceReviewRequest.fromEvent(reviewEvent(eventId: '  ')),
        throwsArgumentError,
      );
    });

    test('rejects a malformed day bucket', () {
      // copyWith cannot alter the frozen day identity, so the malformed
      // shape is replayed through the row decoder, as a corrupt row would
      // arrive after a partial write. The bucket must split into exactly
      // three parts.
      final corrupt = OfflineEvent.fromMap(
        reviewEvent().toMap()..['dayBucket'] = '20261005',
      );
      expect(
        () => AttendanceReviewRequest.fromEvent(corrupt),
        throwsArgumentError,
      );
      // A three-part but non-numeric bucket is rejected too, by parsing.
      final nonNumeric = OfflineEvent.fromMap(
        reviewEvent().toMap()..['dayBucket'] = 'aaaa-bb-cc',
      );
      expect(
        () => AttendanceReviewRequest.fromEvent(nonNumeric),
        throwsA(isA<FormatException>()),
      );
    });

    test('maps dayBucket to local midnight and keeps the event instant',
        () {
      final event = reviewEvent(eventTime: DateTime(2026, 10, 5, 9, 30, 15));
      final request = AttendanceReviewRequest.fromEvent(event);

      expect(
        request.dayBucket,
        DateTime(2026, 10, 5),
        reason: 'local midnight of the day the employee tried to work',
      );
      expect(
        request.deviceEventTime,
        DateTime.fromMillisecondsSinceEpoch(event.deviceEventTimeMs),
      );
      expect(request.kind, 'in');
      expect(request.ownerUid, event.ownerUid);
      expect(request.ownerName, 'Sara');
      expect(request.department, 'HR');
      expect(request.serverDocId, event.serverDocId);
      expect(request.attempts, event.attempts);
      expect(request.photoUrl, isNull, reason: 'never fabricated');
      expect(
        request.reviewReason,
        'Outside geofence at capture time',
      );
      expect(request.status, AttendanceReviewStatus.pending);
      expect(request.requestedAt, isNull);
    });

    test('attaches a photo url only when one is supplied', () {
      expect(
        AttendanceReviewRequest.fromEvent(
          reviewEvent(),
          photoUrl: 'https://example.test/offline.jpg',
        ).photoUrl,
        'https://example.test/offline.jpg',
      );
    });
  });

  group('AttendanceReviewRequest payload vs. Rules contract', () {
    /// Exactly `reviewCreateKeys()` from `firestore.rules`.
    const evidenceKeys = <String>{
      'eventId',
      'ownerUid',
      'ownerName',
      'department',
      'kind',
      'serverDocId',
      'dayBucket',
      'deviceEventTime',
      'latitude',
      'longitude',
      'siteId',
      'siteName',
      'siteRadiusMeters',
      'photoUrl',
      'reviewReason',
      'attempts',
    };

    test('toCreateMap carries exactly the evidence allowlist', () {
      final map = AttendanceReviewRequest.fromEvent(reviewEvent())
          .toCreateMap();

      expect(map.keys.toSet(), evidenceKeys);
      expect(
        map.keys,
        isNot(contains(AttendanceReviewCollection.fStatus)),
        reason: 'the Rules force status=pending; a client cannot claim it',
      );
      expect(
        map.keys,
        isNot(contains(AttendanceReviewCollection.fRequestedAt)),
        reason: 'requestedAt is a server stamp, never client-supplied',
      );
      expect(
        map.keys,
        isNot(contains(AttendanceReviewCollection.fDecidedAt)),
        reason: 'a submission can never carry a verdict',
      );
    });

    test('a submission can never smuggle a verdict', () {
      final map = AttendanceReviewRequest.fromEvent(reviewEvent()).toCreateMap();
      expect(map.containsKey('decidedBy'), isFalse);
      expect(map.containsKey('decidedByName'), isFalse);
      expect(map.containsKey('decisionNote'), isFalse);
      expect(map.containsKey('status'), isFalse);
    });

    test('toCreateMap → fromServerDoc round-trips to an equal request', () {
      final original = AttendanceReviewRequest.fromEvent(
        reviewEvent(eventTime: DateTime(2026, 10, 5, 9, 30, 15)),
        photoUrl: 'https://example.test/e.jpg',
      );
      final server = <String, Object?>{
        ...original.toCreateMap(),
        AttendanceReviewCollection.fStatus: 'pending',
        AttendanceReviewCollection.fRequestedAt: DateTime.now(),
      };

      final decoded = AttendanceReviewRequest.fromServerDoc(
        server,
        id: original.eventId,
      );
      expect(decoded, original);
    });
  });

  group('AttendanceReviewRequest.validate (mirror of the Rules)', () {
    AttendanceReviewRequest request({
      String kind = 'in',
      double latitude = 30.05,
      double longitude = 31.24,
      double radius = 100,
      int attempts = 2,
      String ownerUid = 'emp-1',
      String reason = 'Outside geofence',
    }) => AttendanceReviewRequest(
      eventId: 'evt-1',
      ownerUid: ownerUid,
      ownerName: 'Sara',
      department: 'HR',
      kind: kind,
      serverDocId: '2026-10-05|emp-1|in',
      dayBucket: DateTime(2026, 10, 5),
      deviceEventTime: DateTime(2026, 10, 5, 9, 30),
      latitude: latitude,
      longitude: longitude,
      siteId: 'site-a',
      siteName: 'HQ',
      siteRadiusMeters: radius,
      photoUrl: null,
      reviewReason: reason,
      attempts: attempts,
    );

    test('accepts a well-formed request', () {
      expect(request().validate, returnsNormally);
    });

    test('rejects a kind outside in/out', () {
      expect(() => request(kind: 'inout').validate(), throwsArgumentError);
    });

    test('rejects out-of-range coordinates', () {
      expect(() => request(latitude: 91).validate(), throwsArgumentError);
      expect(() => request(latitude: -91).validate(), throwsArgumentError);
      expect(() => request(longitude: 181).validate(), throwsArgumentError);
      expect(() => request(longitude: -181).validate(), throwsArgumentError);
    });

    test('rejects a non-positive site radius', () {
      expect(() => request(radius: 0).validate(), throwsArgumentError);
      expect(() => request(radius: -5).validate(), throwsArgumentError);
    });

    test('rejects negative attempts', () {
      expect(() => request(attempts: -1).validate(), throwsArgumentError);
    });

    test('rejects empty owner fields', () {
      expect(() => request(ownerUid: '  ').validate(), throwsArgumentError);
      expect(() => request(reason: '  ').validate(), throwsArgumentError);
    });
  });

  group('AttendanceReviewStatus + decision decoding', () {
    test('storage values are exactly the Rules values', () {
      expect(AttendanceReviewStatus.pending.storageValue, 'pending');
      expect(AttendanceReviewStatus.approved.storageValue, 'approved');
      expect(AttendanceReviewStatus.rejected.storageValue, 'rejected');
      expect(
        AttendanceReviewStatus.terminal.map((s) => s.storageValue),
        ['approved', 'rejected'],
      );
      expect(AttendanceReviewStatus.pending.isTerminal, isFalse);
      expect(AttendanceReviewStatus.approved.isTerminal, isTrue);
      expect(AttendanceReviewStatus.rejected.isTerminal, isTrue);
    });

    test('an unknown status throws instead of guessing', () {
      expect(
        () => AttendanceReviewStatus.fromStorage('maybe'),
        throwsArgumentError,
      );
    });

    test('status maps to the local verdict column', () {
      expect(AttendanceReviewStatus.pending.toLocalDecision, isNull);
      expect(
        AttendanceReviewStatus.approved.toLocalDecision,
        OfflineAdminDecision.approved,
      );
      expect(
        AttendanceReviewStatus.rejected.toLocalDecision,
        OfflineAdminDecision.rejected,
      );
      expect(OfflineAdminDecision.approved.storageValue, 'approved');
      expect(OfflineAdminDecision.rejected.storageValue, 'rejected');
      expect(OfflineAdminDecision.tryFromStorage(null), isNull);
      expect(OfflineAdminDecision.tryFromStorage(''), isNull);
      expect(
        OfflineAdminDecision.tryFromStorage('approved'),
        OfflineAdminDecision.approved,
      );
      expect(
        () => OfflineAdminDecision.tryFromStorage('yes'),
        throwsArgumentError,
      );
    });

    test('pending document → no decision ("no news" is not a verdict)', () {
      expect(
        AttendanceReviewDecision.fromServerDoc(
          {AttendanceReviewCollection.fStatus: 'pending'},
          id: 'evt-1',
        ),
        isNull,
      );
      // Even a stale pending doc that still carries decision fields.
      expect(
        AttendanceReviewDecision.fromServerDoc(
          {
            AttendanceReviewCollection.fStatus: 'pending',
            AttendanceReviewCollection.fDecidedBy: 'admin-1',
          },
          id: 'evt-1',
        ),
        isNull,
      );
      // Missing status reads as pending, never as a verdict.
      expect(
        AttendanceReviewDecision.fromServerDoc(const {}, id: 'evt-1'),
        isNull,
      );
    });

    test('terminal document → the decision, with server-stamped time', () {
      final decidedAt = DateTime(2026, 10, 6, 8, 15);
      final decision = AttendanceReviewDecision.fromServerDoc(
        {
          AttendanceReviewCollection.fStatus: 'rejected',
          AttendanceReviewCollection.fDecidedBy: 'admin-7',
          AttendanceReviewCollection.fDecidedByName: 'Nadia',
          AttendanceReviewCollection.fDecidedAt: Timestamp.fromDate(decidedAt),
          AttendanceReviewCollection.fDecisionNote: 'Duplicate of server row',
        },
        id: 'evt-9',
      );

      expect(decision, isNotNull);
      expect(decision!.eventId, 'evt-9');
      expect(decision.status, AttendanceReviewStatus.rejected);
      expect(decision.decidedBy, 'admin-7');
      expect(decision.decidedByName, 'Nadia');
      expect(decision.decidedAt, decidedAt);
      expect(decision.decisionNote, 'Duplicate of server row');
    });

    test('terminal document without a server stamp keeps decidedAt null', () {
      final decision = AttendanceReviewDecision.fromServerDoc(
        {AttendanceReviewCollection.fStatus: 'approved'},
        id: 'evt-9',
      );
      expect(decision, isNotNull);
      expect(decision!.decidedAt, isNull);
      expect(decision.status, AttendanceReviewStatus.approved);
    });
  });
}
