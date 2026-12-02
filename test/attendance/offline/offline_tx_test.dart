import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/offline/offline_tx.dart';

/// P3 decider tests: pure logic, no I/O, no Firebase.
void main() {
  const dayMs = 1728000000000; // fixed local-midnight instant
  const inMs = dayMs + 9 * 3600000;
  const outMs = dayMs + 17 * 3600000;

  PendingCheckIn checkIn({
    String id = 'evt-in-1',
    int time = inMs,
    double lat = 30.0507,
    double lng = 31.2489,
    String siteId = 'site-a',
    String siteName = 'Site A',
  }) => PendingCheckIn(
    eventId: id,
    ownerUid: 'alice',
    userName: 'Alice',
    department: 'Sales',
    dayBucketMs: dayMs,
    eventTimeMs: time,
    latitude: lat,
    longitude: lng,
    siteId: siteId,
    siteName: siteName,
  );

  PendingCheckOut checkOut({
    String id = 'evt-out-1',
    int time = outMs,
  }) => PendingCheckOut(
    eventId: id,
    ownerUid: 'alice',
    eventTimeMs: time,
    latitude: 30.05,
    longitude: 31.24,
    siteId: 'site-b',
    siteName: 'Site B',
  );

  ServerDayDoc acceptedIn({
    String eventId = 'evt-in-1',
    int time = inMs,
    double lat = 30.0507,
    double lng = 31.2489,
    String siteId = 'site-a',
    String siteName = 'Site A',
  }) => ServerDayDoc(
    userId: 'alice',
    dateMs: dayMs,
    checkInTimeMs: time,
    deviceCheckInEventId: eventId,
    deviceEventTimeMs: time,
    checkInLat: lat,
    checkInLng: lng,
    checkInSiteId: siteId,
    checkInSiteName: siteName,
  );

  group('decideCheckIn', () {
    test('absent document creates', () {
      expect(
        OfflineTxDecider.decideCheckIn(event: checkIn(), existing: null),
        OfflineTxAction.create,
      );
    });

    test('identical prior acceptance completes without write', () {
      expect(
        OfflineTxDecider.decideCheckIn(
          event: checkIn(),
          existing: acceptedIn(),
        ),
        OfflineTxAction.alreadyAccepted,
      );
    });

    test('same id with any differing immutable field conflicts', () {
      final variants = <ServerDayDoc>[
        acceptedIn(time: inMs + 1),
        acceptedIn(lat: 30.0508),
        acceptedIn(siteId: 'site-x'),
        acceptedIn(siteName: 'Other'),
        acceptedIn(eventId: 'evt-in-1', time: inMs + 60000),
      ];
      for (final existing in variants) {
        expect(
          OfflineTxDecider.decideCheckIn(event: checkIn(), existing: existing),
          OfflineTxAction.conflict,
        );
      }
    });

    test('different accepted check-in is never overwritten', () {
      expect(
        OfflineTxDecider.decideCheckIn(
          event: checkIn(),
          existing: acceptedIn(eventId: 'evt-other'),
        ),
        OfflineTxAction.conflict,
      );
    });
  });

  group('decideCheckOut', () {
    test('absent document means no check-in', () {
      expect(
        OfflineTxDecider.decideCheckOut(event: checkOut(), existing: null),
        OfflineTxAction.noCheckIn,
      );
    });

    test('record without check-in time means no check-in', () {
      expect(
        OfflineTxDecider.decideCheckOut(
          event: checkOut(),
          existing: const ServerDayDoc(userId: 'alice', dateMs: dayMs),
        ),
        OfflineTxAction.noCheckIn,
      );
    });

    test('valid later checkout writes', () {
      expect(
        OfflineTxDecider.decideCheckOut(
          event: checkOut(),
          existing: acceptedIn(),
        ),
        OfflineTxAction.checkout,
      );
    });

    test('checkout earlier than check-in conflicts', () {
      expect(
        OfflineTxDecider.decideCheckOut(
          event: checkOut(time: inMs - 1),
          existing: acceptedIn(),
        ),
        OfflineTxAction.conflict,
      );
    });

    test('identical prior checkout completes without write', () {
      final existing = ServerDayDoc(
        userId: 'alice',
        dateMs: dayMs,
        checkInTimeMs: inMs,
        checkOutTimeMs: outMs,
        deviceCheckInEventId: 'evt-in-1',
        deviceEventTimeMs: inMs,
        deviceCheckOutEventId: 'evt-out-1',
        deviceCheckOutTimeMs: outMs,
        checkOutLat: 30.05,
        checkOutLng: 31.24,
        checkOutSiteId: 'site-b',
        checkOutSiteName: 'Site B',
      );
      expect(
        OfflineTxDecider.decideCheckOut(event: checkOut(), existing: existing),
        OfflineTxAction.checkoutAlreadyAccepted,
      );
    });

    test('different accepted checkout conflicts', () {
      final existing = ServerDayDoc(
        userId: 'alice',
        dateMs: dayMs,
        checkInTimeMs: inMs,
        checkOutTimeMs: outMs,
        deviceCheckInEventId: 'evt-in-1',
        deviceEventTimeMs: inMs,
        deviceCheckOutEventId: 'evt-out-9',
        deviceCheckOutTimeMs: outMs,
      );
      expect(
        OfflineTxDecider.decideCheckOut(event: checkOut(), existing: existing),
        OfflineTxAction.conflict,
      );
    });

    test('same checkout id with different time conflicts', () {
      final existing = ServerDayDoc(
        userId: 'alice',
        dateMs: dayMs,
        checkInTimeMs: inMs,
        checkOutTimeMs: outMs + 60000,
        deviceCheckInEventId: 'evt-in-1',
        deviceEventTimeMs: inMs,
        deviceCheckOutEventId: 'evt-out-1',
        deviceCheckOutTimeMs: outMs + 60000,
      );
      expect(
        OfflineTxDecider.decideCheckOut(event: checkOut(), existing: existing),
        OfflineTxAction.conflict,
      );
    });
  });
}
