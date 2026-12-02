import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/offline/offline_policy.dart';
import 'package:attendance/features/attendance/offline/offline_session_store.dart';
import 'package:attendance/features/attendance/offline/site_cache_store.dart';

/// P1 policy tests: pure decisions, no I/O, no Firebase.
void main() {
  const hourMs = 3600 * 1000;
  const dayMs = 24 * hourMs;
  const now = 1000000000000;

  CachedSite site({bool active = true}) => CachedSite(
    siteId: 'site-a',
    name: 'HQ',
    latitude: 30.0507,
    longitude: 31.2489,
    radiusMeters: 100.0,
    isActive: active,
    cachedAtMs: now,
  );

  const session = OfflineSession(
    uid: 'emp-1',
    name: 'Sara',
    department: 'HR',
    role: 'employee',
    status: 'active',
    boundDeviceId: 'android:abc123',
    cachedAtMs: now,
  );

  OfflineEligibility decide({
    String? firebaseUid = 'emp-1',
    OfflineSession? sess = session,
    String? deviceId = 'android:abc123',
    bool deviceReadable = true,
    List<CachedSite>? sites,
    int? cachedAt = now,
  }) {
    return evaluateOfflineEligibility(
      firebaseUid: firebaseUid,
      session: sess,
      deviceId: deviceId,
      deviceReadable: deviceReadable,
      cachedSites: sites ?? [site()],
      sitesCachedAtMs: cachedAt,
      nowMs: now,
    );
  }

  group('classifySiteCache', () {
    test('null timestamp is missing', () {
      expect(
        classifySiteCache(cachedAtMs: null, nowMs: now),
        SiteCacheFreshness.missing,
      );
    });

    test('fresh up to exactly 24h', () {
      expect(
        classifySiteCache(cachedAtMs: now, nowMs: now),
        SiteCacheFreshness.fresh,
      );
      expect(
        classifySiteCache(
          cachedAtMs: now - 24 * hourMs,
          nowMs: now,
        ),
        SiteCacheFreshness.fresh,
      );
    });

    test('older than 24h is stale; older than 7d is expired', () {
      expect(
        classifySiteCache(
          cachedAtMs: now - 24 * hourMs - 1,
          nowMs: now,
        ),
        SiteCacheFreshness.stale,
      );
      expect(
        classifySiteCache(
          cachedAtMs: now - 7 * dayMs,
          nowMs: now,
        ),
        SiteCacheFreshness.stale,
      );
      expect(
        classifySiteCache(
          cachedAtMs: now - 7 * dayMs - 1,
          nowMs: now,
        ),
        SiteCacheFreshness.expired,
      );
    });

    test('future-dated cache (clock moved) counts as fresh', () {
      expect(
        classifySiteCache(cachedAtMs: now + hourMs, nowMs: now),
        SiteCacheFreshness.fresh,
      );
    });
  });

  group('evaluateOfflineEligibility decision table', () {
    test('fully valid state is eligible on a fresh cache', () {
      final verdict = decide();
      expect(verdict.eligible, isTrue);
      expect(verdict.denyReason, isNull);
      expect(verdict.siteFreshness, SiteCacheFreshness.fresh);
      expect(verdict.staleCacheAllowed, isFalse);
    });

    test('stale cache is eligible with the review flag', () {
      final verdict = decide(cachedAt: now - 2 * dayMs);
      expect(verdict.eligible, isTrue);
      expect(verdict.siteFreshness, SiteCacheFreshness.stale);
      expect(verdict.staleCacheAllowed, isTrue);
    });

    test('each failure denies with its own reason', () {
      final cases = <String, OfflineEligibility>{
        'noFirebaseUser': decide(firebaseUid: null),
        'noSession': decide(sess: null),
        'uidMismatch': decide(firebaseUid: 'emp-2'),
        'inactiveAccount': decide(
          sess: const OfflineSession(
            uid: 'emp-1',
            name: 'Sara',
            department: 'HR',
            role: 'employee',
            status: 'inactive',
            boundDeviceId: 'android:abc123',
            cachedAtMs: now,
          ),
        ),
        'deviceUnreadable': decide(deviceReadable: false, deviceId: null),
        'bindingMismatch': decide(deviceId: 'android:other'),
        'nullBinding': decide(
          sess: const OfflineSession(
            uid: 'emp-1',
            name: 'Sara',
            department: 'HR',
            role: 'employee',
            status: 'active',
            boundDeviceId: null,
            cachedAtMs: now,
          ),
        ),
        'sitesMissing': decide(cachedAt: null),
        'sitesEmpty': decide(sites: []),
        'sitesExpired': decide(cachedAt: now - 8 * dayMs),
      };
      final expected = {
        'noFirebaseUser': OfflineDenyReason.noFirebaseUser,
        'noSession': OfflineDenyReason.noSession,
        'uidMismatch': OfflineDenyReason.uidMismatch,
        'inactiveAccount': OfflineDenyReason.inactiveAccount,
        'deviceUnreadable': OfflineDenyReason.deviceUnreadable,
        'bindingMismatch': OfflineDenyReason.bindingMismatch,
        'nullBinding': OfflineDenyReason.bindingMismatch,
        'sitesMissing': OfflineDenyReason.sitesMissing,
        'sitesEmpty': OfflineDenyReason.sitesEmpty,
        'sitesExpired': OfflineDenyReason.sitesExpired,
      };
      cases.forEach((name, verdict) {
        expect(verdict.eligible, isFalse, reason: name);
        expect(verdict.denyReason, expected[name], reason: name);
        expect(verdict.staleCacheAllowed, isFalse, reason: name);
      });
    });

    test('all-inactive cached sites deny as empty', () {
      final verdict = decide(sites: [site(active: false)]);
      expect(verdict.eligible, isFalse);
      expect(verdict.denyReason, OfflineDenyReason.sitesEmpty);
    });
  });

  group('network vs authorization discrimination', () {
    test('transport failures count as network failures', () {
      expect(
        isNetworkFailure(
          FirebaseException(plugin: 'firestore', code: 'unavailable'),
        ),
        isTrue,
      );
      expect(
        isNetworkFailure(
          FirebaseException(plugin: 'firestore', code: 'network-request-failed'),
        ),
        isTrue,
      );
      expect(isNetworkFailure(const SocketException('closed')), isTrue);
    });

    test('only permission-denied counts as authorization refusal', () {
      final denied = FirebaseException(
        plugin: 'firestore',
        code: 'permission-denied',
      );
      expect(isPermissionDenied(denied), isTrue);
      expect(isNetworkFailure(denied), isFalse);
      expect(
        isPermissionDenied(
          FirebaseException(plugin: 'firestore', code: 'unavailable'),
        ),
        isFalse,
      );
      expect(isPermissionDenied(Exception('nope')), isFalse);
    });
  });
}
