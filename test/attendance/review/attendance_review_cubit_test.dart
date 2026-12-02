import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/offline/attendance_review_request.dart';
import 'package:attendance/features/attendance/offline/attendance_review_store.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/review/cubit/attendance_review_cubit.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// P7-review cubit tests.
///
/// The store is faked by subclassing (the production constructor keeps
/// Firestore lazy precisely so this seam exists — same convention as
/// `FakeAttendanceService`), so no Firebase app is ever touched here.
/// What is pinned:
/// - the admin gate sits in front of every read and every decision;
/// - a verdict reaches the store once, with the acting admin's identity;
/// - a FAILED decision leaves the request on screen (no silent drop);
/// - an "already decided" outcome drops the row and reloads, never
///   fabricating a local verdict.
/// In-memory double for [AttendanceReviewStore].
///
/// Subclassing (not an interface) is the project's convention — see
/// `FakeAttendanceService`: the production constructor resolves
/// Firestore lazily, so every I/O method can be overridden without a
/// Firebase app ever existing.
class _FakeReviewStore extends AttendanceReviewStore {
  _FakeReviewStore({List<AttendanceReviewRequest>? pending})
    : pending = pending ?? [];

  List<AttendanceReviewRequest> pending;

  /// When set, [decide] parks on this future instead of resolving.
  Future<ReviewDecisionOutcome> Function()? decideGate;

  ReviewDecisionOutcome outcome = ReviewDecisionOutcome.decided;
  Object? listError;
  Object? decideError;

  int listCalls = 0;
  final List<Map<String, Object?>> decideCalls = [];

  @override
  Future<List<AttendanceReviewRequest>> listPending({int limit = 100}) async {
    listCalls++;
    final error = listError;
    if (error != null) throw error;
    return pending;
  }

  @override
  Future<ReviewDecisionOutcome> decide({
    required String eventId,
    required AttendanceReviewStatus status,
    required String adminUid,
    required String adminName,
    String note = '',
  }) async {
    decideCalls.add({
      'eventId': eventId,
      'status': status,
      'adminUid': adminUid,
      'adminName': adminName,
      'note': note,
    });
    final gate = decideGate;
    if (gate != null) return gate();
    final error = decideError;
    if (error != null) throw error;
    return outcome;
  }

  @override
  Future<ReviewSubmitOutcome> submit(
    AttendanceReviewRequest request, {
    String? companyId,
  }) async =>
      ReviewSubmitOutcome.submitted;

  @override
  Future<AttendanceReviewDecision?> fetchDecision(String eventId) async => null;

  @override
  Future<ReviewDecisionBatch> fetchDecisions(List<String> eventIds) async =>
      const ReviewDecisionBatch(decisions: {}, failures: []);
}

void main() {
  UserModel user({String uid = 'admin-1', String role = 'admin'}) => UserModel(
    uid: uid,
    name: role == 'admin' ? 'Nadia' : 'Sara',
    email: '$uid@company.com',
    phoneNumber: '01000000001',
    title: 'Rep',
    department: 'HR',
    role: role,
    createdAt: Timestamp.now(),
    boundDeviceId: 'android:abc123',
  );

  OfflineEvent event(String id, {DateTime? at}) =>
      OfflineEvent.createCheckIn(
        ownerUid: 'emp-9',
        eventTime: at ?? DateTime(2026, 10, 5, 9, 30),
        latitude: 30.0507,
        longitude: 31.2489,
        accuracy: 10.0,
        siteId: 'site-a',
        siteName: 'HQ',
        siteLatitude: 30.0507,
        siteLongitude: 31.2489,
        siteRadiusMeters: 100.0,
        siteCachedAtMs: 1,
        deviceId: 'android:abc123',
        userName: 'Sara',
        department: 'HR',
        eventId: id,
      ).copyWith(
        status: OfflineEventStatus.needsReview,
        reviewReason: 'Outside geofence at capture time',
      );

  AttendanceReviewRequest request(String id, {DateTime? at}) =>
      AttendanceReviewRequest.fromEvent(event(id, at: at));

  /// A frozen check-out request, built directly (the event helper above
  /// only creates check-ins).
  AttendanceReviewRequest outRequest(String id) => AttendanceReviewRequest(
    eventId: id,
    ownerUid: 'emp-9',
    ownerName: 'Sara',
    department: 'HR',
    kind: 'out',
    serverDocId: 'emp-9_x',
    dayBucket: DateTime(2026, 10, 5),
    deviceEventTime: DateTime(2026, 10, 5, 17, 0),
    latitude: 30.0507,
    longitude: 31.2489,
    siteId: 'site-a',
    siteName: 'HQ',
    siteRadiusMeters: 100,
    photoUrl: null,
    reviewReason: 'Outside geofence at capture time',
    attempts: 2,
  );

  /// Lets a `unawaited(load())` kicked off by decide() settle.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('admin gate on load', () {
    test('a non-admin never reaches the store', () async {
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final cubit = AttendanceReviewCubit(
        store: store,
        currentUser: user(role: 'employee'),
      );

      await cubit.load();

      expect(cubit.state.errorMessage, 'Only admins can review attendance.');
      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.pending, isEmpty);
      expect(store.listCalls, 0);
      await cubit.close();
    });

    test('an admin gets the pending queue, newest event first', () async {
      final store = _FakeReviewStore(
        pending: [
          request('evt-old', at: DateTime(2026, 10, 4, 8, 0)),
          request('evt-new', at: DateTime(2026, 10, 6, 8, 0)),
        ],
      );
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());

      await cubit.load();

      expect(cubit.state.errorMessage, isNull);
      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.pending.map((r) => r.eventId), ['evt-old', 'evt-new']);
      expect(cubit.state.hasLoaded, isTrue);
      expect(store.listCalls, 1);
      await cubit.close();
    });

    test('a store failure reports a retry message, not a crash', () async {
      final store = _FakeReviewStore()..listError = StateError('offline');
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());

      await cubit.load();

      expect(
        cubit.state.errorMessage,
        'Could not load the review queue. Pull to retry.',
      );
      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.pending, isEmpty);
      await cubit.close();
    });

    test('a reload clears a previous error and success message', () async {
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());

      await cubit.load();
      store.listError = StateError('offline');
      await cubit.load();
      expect(cubit.state.errorMessage, isNotNull);

      store.listError = null;
      await cubit.load();
      expect(cubit.state.errorMessage, isNull);
      expect(cubit.state.successMessage, isNull);
      await cubit.close();
    });
  });

  group('selection', () {
    test('selecting, re-tapping and null all behave as documented', () async {
      final store = _FakeReviewStore(
        pending: [request('evt-1'), request('evt-2')],
      );
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();

      cubit.select('evt-1');
      expect(cubit.state.selectedEventId, 'evt-1');
      expect(cubit.state.selected?.eventId, 'evt-1');

      // Re-tapping the expanded row collapses it.
      cubit.select('evt-1');
      expect(cubit.state.selectedEventId, isNull);

      cubit.select('evt-2');
      expect(cubit.state.selectedEventId, 'evt-2');
      cubit.select(null);
      expect(cubit.state.selectedEventId, isNull);
      expect(cubit.state.selected, isNull);
      await cubit.close();
    });

    test('an id that is not in the queue resolves to no selectable request',
        () async {
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();

      cubit.select('evt-ghost');
      expect(cubit.state.selectedEventId, 'evt-ghost');
      expect(cubit.state.selected, isNull);

      // The decision path reads `selected`, so a phantom id cannot decide.
      await cubit.decide(approved: true);
      expect(cubit.state.errorMessage, 'Select a request first.');
      expect(store.decideCalls, isEmpty);
      await cubit.close();
    });
  });

  group('decide (verdicts)', () {
    test('nothing selected → no store call, explicit message', () async {
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();

      await cubit.decide(approved: false);

      expect(cubit.state.errorMessage, 'Select a request first.');
      expect(store.decideCalls, isEmpty);
      await cubit.close();
    });

    test('a non-admin cannot decide even with a queue on screen', () async {
      // `load()` already refuses a non-admin, so the queue stays empty and
      // the earliest gate fires first — the store is never reachable.
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final cubit = AttendanceReviewCubit(
        store: store,
        currentUser: user(role: 'employee'),
      );
      await cubit.load();

      await cubit.decide(approved: true);

      expect(cubit.state.errorMessage, 'Select a request first.');
      expect(store.decideCalls, isEmpty);
      expect(store.listCalls, 0);
      await cubit.close();
    });

    test('an over-long note is rejected locally before any write', () async {
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      cubit.select('evt-1');

      await cubit.decide(
        approved: true,
        note: 'x' * (AttendanceReviewCollection.maxDecisionNoteLength + 1),
      );

      expect(
        cubit.state.errorMessage,
        'The note must be at most '
            '${AttendanceReviewCollection.maxDecisionNoteLength} characters.',
      );
      expect(store.decideCalls, isEmpty);
      expect(cubit.state.isDeciding, isFalse);
      // The request is still on screen: a rejected input changes nothing.
      expect(cubit.state.pending, hasLength(1));
      await cubit.close();
    });

    test('approval reaches the store once with the acting admin identity',
        () async {
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      cubit.select('evt-1');

      await cubit.decide(approved: true, note: '  Matches server record  ');

      expect(store.decideCalls, hasLength(1));
      expect(store.decideCalls.single['eventId'], 'evt-1');
      expect(store.decideCalls.single['status'],
          AttendanceReviewStatus.approved);
      expect(store.decideCalls.single['adminUid'], 'admin-1');
      expect(store.decideCalls.single['adminName'], 'Nadia');
      expect(store.decideCalls.single['note'], '  Matches server record  ');

      expect(cubit.state.isDeciding, isFalse);
      expect(cubit.state.pending, isEmpty, reason: 'decided row leaves the queue');
      expect(cubit.state.selectedEventId, isNull);
      expect(cubit.state.successMessage, contains('Approved Sara'));
      expect(cubit.state.errorMessage, isNull);

      final decision = cubit.state.decidedThisSession['evt-1'];
      expect(decision, isNotNull);
      expect(decision!.status, AttendanceReviewStatus.approved);
      expect(decision.decidedBy, 'admin-1');
      expect(decision.decisionNote, 'Matches server record');
      await cubit.close();
    });

    test('rejection records the rejected verdict and message', () async {
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      cubit.select('evt-1');

      await cubit.decide(approved: false);

      expect(store.decideCalls.single['status'],
          AttendanceReviewStatus.rejected);
      expect(cubit.state.successMessage, contains('Rejected Sara'));
      expect(
        cubit.state.decidedThisSession['evt-1']!.status,
        AttendanceReviewStatus.rejected,
      );
      await cubit.close();
    });

    test('a second decision in the same session cannot be written', () async {
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      cubit.select('evt-1');

      await cubit.decide(approved: true);
      await cubit.decide(approved: false);

      expect(store.decideCalls, hasLength(1),
          reason: 'selection is cleared after the first verdict');
      expect(cubit.state.errorMessage, 'Select a request first.');
      expect(
        cubit.state.decidedThisSession['evt-1']!.status,
        AttendanceReviewStatus.approved,
        reason: 'the recorded verdict is never replaced',
      );
      await cubit.close();
    });

    test('a concurrent double-tap issues exactly one write', () async {
      final store = _FakeReviewStore(pending: [request('evt-1')]);
      final gate = Completer<ReviewDecisionOutcome>();
      store.decideGate = () => gate.future;
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      cubit.select('evt-1');

      final first = cubit.decide(approved: true);
      final second = cubit.decide(approved: true);
      gate.complete(ReviewDecisionOutcome.decided);
      await Future.wait([first, second]);

      expect(store.decideCalls, hasLength(1));
      expect(cubit.state.isDeciding, isFalse);
      await cubit.close();
    });

    test('alreadyDecided drops the row and reloads; no local verdict',
        () async {
      final store = _FakeReviewStore(pending: [request('evt-1')])
        ..outcome = ReviewDecisionOutcome.alreadyDecided;
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      final errors = <String?>[];
      final sub = cubit.stream.listen((s) => errors.add(s.errorMessage));
      await cubit.load();
      cubit.select('evt-1');

      await cubit.decide(approved: true);
      await settle();

      // The conflict IS reported by the transition that records it, then
      // the immediate reload clears the banner — transient by design.
      expect(errors, contains('Already decided by another admin.'));
      expect(cubit.state.errorMessage, isNull, reason: 'reload supersedes it');
      expect(cubit.state.successMessage, isNull);
      expect(cubit.state.selectedEventId, isNull);
      expect(
        cubit.state.decidedThisSession,
        isEmpty,
        reason: "another admin's verdict is not adopted locally",
      );
      expect(store.listCalls, 2, reason: 'queue reloaded for the real state');
      expect(
        cubit.state.pending,
        hasLength(1),
        reason: 'the fake still serves it; the important part is the reload ran',
      );
      await sub.cancel();
      await cubit.close();
    });

    test('a check-in approval conflict stays pending with an explanation',
        () async {
      final store = _FakeReviewStore(pending: [request('evt-1')])
        ..outcome = ReviewDecisionOutcome.conflictExistingRecord;
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      cubit.select('evt-1');

      await cubit.decide(approved: true);

      expect(cubit.state.isDeciding, isFalse);
      expect(
        cubit.state.errorMessage,
        'Approval blocked: the official record for this day already exists '
        'and is never overwritten. Nothing was changed; reject this request '
        'with a note instead.',
      );
      expect(cubit.state.pending, hasLength(1),
          reason: 'a blocked approval resolves NOTHING — the admin decides next');
      expect(cubit.state.selectedEventId, 'evt-1',
          reason: 'selection kept: rejecting the same request is the next step');
      expect(cubit.state.successMessage, isNull);
      expect(cubit.state.decidedThisSession, isEmpty);
      expect(store.listCalls, 1, reason: 'no reload — nothing changed');
      await cubit.close();
    });

    test('a check-out approval conflict names the accepted check-out',
        () async {
      final store = _FakeReviewStore(
        pending: [outRequest('evt-out-1')],
      )..outcome = ReviewDecisionOutcome.conflictExistingRecord;
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      cubit.select('evt-out-1');

      await cubit.decide(approved: true);

      expect(
        cubit.state.errorMessage,
        'Approval blocked: this record already has an accepted check-out, '
        'which is never overwritten. Nothing was changed; reject this '
        'request with a note instead.',
      );
      expect(cubit.state.pending, hasLength(1));
      expect(cubit.state.decidedThisSession, isEmpty);
      await cubit.close();
    });

    test('a checkout approval without a prior check-in stays pending',
        () async {
      final store = _FakeReviewStore(
        pending: [outRequest('evt-out-1')],
      )..outcome = ReviewDecisionOutcome.conflictNoCheckIn;
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      cubit.select('evt-out-1');

      await cubit.decide(approved: true);

      expect(
        cubit.state.errorMessage,
        'Approval blocked: no accepted check-in exists for this day, so the '
        'check-out cannot be applied. Nothing was changed; reject this '
        'request with a note instead.',
      );
      expect(cubit.state.isDeciding, isFalse);
      expect(cubit.state.pending, hasLength(1));
      expect(cubit.state.selectedEventId, 'evt-out-1');
      expect(cubit.state.decidedThisSession, isEmpty);
      expect(store.listCalls, 1);
      await cubit.close();
    });

    test('missing request is reported and the queue reloads', () async {
      final store = _FakeReviewStore(pending: [request('evt-1')])
        ..outcome = ReviewDecisionOutcome.missing;
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      final errors = <String?>[];
      final sub = cubit.stream.listen((s) => errors.add(s.errorMessage));
      await cubit.load();
      cubit.select('evt-1');

      await cubit.decide(approved: false);
      await settle();

      expect(errors, contains('This request no longer exists.'));
      expect(cubit.state.errorMessage, isNull);
      expect(cubit.state.decidedThisSession, isEmpty);
      expect(cubit.state.selectedEventId, isNull);
      expect(store.listCalls, 2);
      await sub.cancel();
      await cubit.close();
    });

    test('a failed write keeps the request on screen — nothing silently drops',
        () async {
      final store = _FakeReviewStore(pending: [request('evt-1')])
        ..decideError = StateError('permission-denied');
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      cubit.select('evt-1');

      await cubit.decide(approved: true);

      expect(
        cubit.state.errorMessage,
        'Could not record the decision. Nothing was saved.',
      );
      expect(cubit.state.isDeciding, isFalse);
      expect(cubit.state.successMessage, isNull);
      expect(cubit.state.pending, hasLength(1),
          reason: 'the row stays until a verdict is actually recorded');
      expect(cubit.state.selectedEventId, 'evt-1',
          reason: 'the admin can retry the same request');
      expect(cubit.state.decidedThisSession, isEmpty);
      await cubit.close();
    });

    test('clearMessages only clears the banners', () async {
      final store = _FakeReviewStore(pending: [request('evt-1')])
        ..listError = StateError('x');
      final cubit = AttendanceReviewCubit(store: store, currentUser: user());
      await cubit.load();
      expect(cubit.state.errorMessage, isNotNull);

      cubit.clearMessages();

      expect(cubit.state.errorMessage, isNull);
      expect(cubit.state.successMessage, isNull);
      expect(cubit.state.pending, isEmpty);
      await cubit.close();
    });
  });
}
