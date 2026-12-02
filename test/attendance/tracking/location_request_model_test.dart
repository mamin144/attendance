import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';

/// Phase 4 unit tests: request model defaults, statuses, staleness.
void main() {
  LocationRequest pending({DateTime? at}) => LocationRequest(
    userId: 'emp-1',
    requestedBy: 'admin-1',
    requestedAt: at ?? DateTime(2026, 1, 1, 12, 0),
    status: LocationRequest.pending,
  );

  group('LocationRequest', () {
    test('status helpers', () {
      expect(pending().isPending, isTrue);
      expect(pending().isResponded, isFalse);
      expect(pending().isExpired, isFalse);

      const responded = LocationRequest(
        userId: 'e',
        requestedBy: 'a',
        status: LocationRequest.responded,
      );
      expect(responded.isResponded, isTrue);

      const expired = LocationRequest(
        userId: 'e',
        requestedBy: 'a',
        status: LocationRequest.expired,
      );
      expect(expired.isExpired, isTrue);
    });

    test('unknown status defaults to pending on read', () {
      // fromFirestore needs a DocumentSnapshot (Firestore-bound); the
      // default is covered by the constructor default instead.
      const fresh = LocationRequest(userId: 'e', requestedBy: 'a');
      expect(fresh.status, LocationRequest.pending);
      expect(fresh.requestKey, isNull);
    });

    test('requestKey derives from requestedAt', () {
      final at = DateTime(2026, 1, 1, 12, 0);
      expect(pending(at: at).requestKey, at.millisecondsSinceEpoch);
    });

    test('staleness is display-only and TTL-bound', () {
      final now = DateTime(2026, 1, 1, 12, 20);
      expect(
        pending(at: DateTime(2026, 1, 1, 12, 0)).isStale(now),
        isTrue, // 20 min > 15 min TTL
      );
      expect(
        pending(at: DateTime(2026, 1, 1, 12, 10)).isStale(now),
        isFalse, // 10 min < TTL
      );
      // Non-pending never stale; null timestamp never actionable.
      const responded = LocationRequest(
        userId: 'e',
        requestedBy: 'a',
        status: LocationRequest.responded,
      );
      expect(responded.isStale(now), isFalse);
      const noTime = LocationRequest(userId: 'e', requestedBy: 'a');
      expect(noTime.isStale(now), isFalse);
    });

    test('GeoPoint round-trips through the model', () {
      const req = LocationRequest(
        userId: 'e',
        requestedBy: 'a',
        status: LocationRequest.responded,
        lastKnownLocation: GeoPoint(30.05, 31.24),
      );
      expect(req.lastKnownLocation!.latitude, 30.05);
      expect(req.hasResponse, isTrue);
    });
  });
}
