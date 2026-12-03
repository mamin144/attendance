import 'package:attendance/features/attendance/offline/attendance_tx_store.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:attendance/features/attendance/offline/offline_tx.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/features/face/core/face_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// An offline punch keeps its face result from capture to upload, and a
/// stored row can never claim more than a real on-device match.
void main() {
  setUpAll(sqfliteFfiInit);

  final verified = FaceCheckResult.fromOutcome(FaceOutcome.verified, 0.83);

  OfflineEvent event({
    OfflineEventKind kind = OfflineEventKind.checkIn,
    FaceCheckResult face = FaceCheckResult.none,
  }) {
    final t = DateTime(2026, 12, 3, 9);
    final build = kind == OfflineEventKind.checkIn
        ? OfflineEvent.createCheckIn
        : OfflineEvent.createCheckOut;
    return build(
      ownerUid: 'emp-1',
      eventTime: t,
      latitude: 30.05,
      longitude: 31.24,
      siteId: 'site-a',
      siteName: 'HQ',
      siteLatitude: 30.05,
      siteLongitude: 31.24,
      siteRadiusMeters: 100,
      siteCachedAtMs: 1,
      deviceId: 'android:x',
      userName: 'Sara',
      department: 'HR',
      companyId: 'A',
      face: face,
    );
  }

  test('a captured event holds its face result', () {
    final e = event(face: verified);
    expect(e.face.verified, isTrue);
    expect(e.face.method, 'onDeviceFace');
    expect(e.face.score, 0.83);
    expect(event().face.method, 'none');
  });

  test('face result survives the SQLite row', () async {
    final db = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    final queue = OfflineQueue(db);
    final e = event(face: verified);
    await queue.insertEvent(e);
    final back = await queue.getById(e.eventId);
    expect(back!.face.verified, isTrue);
    expect(back.face.score, 0.83);
    expect(back, e);
    await db.close();
  });

  test('a stored row cannot claim verification without a face score', () {
    final row = event().toMap()
      ..['faceVerified'] = 1
      ..['faceMethod'] = 'none';
    expect(OfflineEvent.fromMap(row).face.verified, isFalse);
    final noScore = event().toMap()
      ..['faceVerified'] = 1
      ..['faceMethod'] = 'onDeviceFace'
      ..['faceScore'] = null;
    expect(OfflineEvent.fromMap(noScore).face.verified, isFalse);
  });

  test('offline check-in payload carries the face result', () {
    final map = FirestoreAttendanceTxStore.checkInFields(
      PendingCheckIn(
        eventId: 'e1',
        ownerUid: 'emp-1',
        userName: 'Sara',
        department: 'HR',
        dayBucketMs: 0,
        eventTimeMs: 1,
        latitude: 1,
        longitude: 2,
        siteId: 's',
        siteName: 'S',
        face: verified,
      ),
    );
    expect(map['checkInVerified'], isTrue);
    expect(map['checkInFaceMethod'], 'onDeviceFace');
    expect(map['checkInFaceScore'], 0.83);
  });

  test('offline check-out payload carries the face result', () {
    final map = FirestoreAttendanceTxStore.checkOutFields(
      PendingCheckOut(
        eventId: 'e2',
        ownerUid: 'emp-1',
        eventTimeMs: 1,
        latitude: 1,
        longitude: 2,
        siteId: 's',
        siteName: 'S',
        face: verified,
      ),
    );
    expect(map['checkOutVerified'], isTrue);
    expect(map['checkOutFaceMethod'], 'onDeviceFace');
    expect(map['checkOutFaceScore'], 0.83);
  });

  test('without a face check offline payloads stay unverified', () {
    final map = FirestoreAttendanceTxStore.checkOutFields(
      const PendingCheckOut(
        eventId: 'e2',
        ownerUid: 'emp-1',
        eventTimeMs: 1,
        latitude: 1,
        longitude: 2,
        siteId: 's',
        siteName: 'S',
      ),
    );
    expect(map['checkOutVerified'], isFalse);
    expect(map['checkOutFaceMethod'], 'none');
    expect(map['checkOutFaceScore'], isNull);
  });
}
