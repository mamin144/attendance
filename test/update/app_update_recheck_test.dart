import 'dart:io';

import 'package:attendance/core/update/app_update_gate.dart';
import 'package:attendance/core/update/app_update_manager.dart';
import 'package:attendance/core/update/app_update_policy.dart';
import 'package:attendance/core/update/client_build.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/features/attendance/offline/attendance_tx_store.dart';
import 'package:attendance/features/attendance/offline/offline_tx.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Item 5 (server-enforced update floor): the client half.
///
/// The rules half (`clientBuildOk`) is covered by
/// `test/rules/firestore_rules_hardening.test.mjs` against the emulator.
void main() {
  setUp(() {
    AppUpdateSignal.reset();
    ClientBuild.debugReset();
  });
  tearDown(() {
    AppUpdateSignal.reset();
    ClientBuild.debugReset();
  });

  group('AppUpdateSignal.requestRecheck', () {
    test('runs the attached sink once per request', () {
      var calls = 0;
      void sink() => calls++;
      AppUpdateSignal.attachRecheck(sink);
      AppUpdateSignal.requestRecheck();
      AppUpdateSignal.requestRecheck();
      expect(calls, 2);
    });

    test('a request made before attach is replayed once on attach', () {
      AppUpdateSignal.requestRecheck();
      AppUpdateSignal.requestRecheck();
      var calls = 0;
      AppUpdateSignal.attachRecheck(() => calls++);
      expect(calls, 1);
    });

    test('detach removes only its own sink', () {
      var a = 0;
      var b = 0;
      void sinkA() => a++;
      void sinkB() => b++;
      AppUpdateSignal.attachRecheck(sinkA);
      AppUpdateSignal.attachRecheck(sinkB); // a newer gate took over
      AppUpdateSignal.detachRecheck(sinkA); // stale gate must not steal it
      AppUpdateSignal.requestRecheck();
      expect(a, 0);
      expect(b, 1);

      AppUpdateSignal.detachRecheck(sinkB);
      AppUpdateSignal.requestRecheck(); // now pending, nobody runs
      expect(b, 1);
    });

    test('a re-check is not a rejection: it never blocks by itself', () {
      final manager = AppUpdateManager();
      addTearDown(manager.dispose);
      AppUpdateSignal.attach(manager.report);
      AppUpdateSignal.requestRecheck();
      expect(manager.isBlocked, isFalse);
    });
  });

  group('AppUpdateGate re-check on server refusal', () {
    Future<void> pumpGate(
      WidgetTester tester,
      GlobalKey<NavigatorState> navKey,
      Future<AppUpdatePolicy?> Function() loadPolicy,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => AppUpdateGate(
            navigatorKey: navKey,
            loadPolicy: loadPolicy,
            loadVersion: () async => const AppVersion('1.0.2', 3),
            launchUpdate: (_) async => true,
            child: child!,
          ),
          home: const Scaffold(body: Text('home')),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump();
    }

    testWidgets('blocks when the re-read policy raised the floor',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      AppUpdatePolicy? policy; // no floor at startup
      var reads = 0;
      await pumpGate(tester, navKey, () async {
        reads++;
        return policy;
      });
      expect(find.byType(AppUpdateRequiredView), findsNothing);
      final readsAtStart = reads;

      // The admin raised the floor mid-session; a write is refused.
      policy = const AppUpdatePolicy(minimumBuild: 4);
      AppUpdateSignal.requestRecheck();
      await settle(tester);

      expect(reads, greaterThan(readsAtStart));
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
    });

    testWidgets('does not block when the refusal was something else',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      var reads = 0;
      await pumpGate(tester, navKey, () async {
        reads++;
        // Floor is at or below the installed build: denial was e.g. clock.
        return const AppUpdatePolicy(minimumBuild: 3);
      });
      final readsAtStart = reads;

      AppUpdateSignal.requestRecheck();
      await settle(tester);

      expect(reads, greaterThan(readsAtStart));
      expect(find.byType(AppUpdateRequiredView), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });
  });

  group('firestore.rules parity (text pins; behavior is in the emulator suite)',
      () {
    final rules = File('firestore.rules').readAsStringSync();
    String block(String from, String to) =>
        rules.substring(rules.indexOf(from), rules.indexOf(to));

    test('employee attendance writes are gated on the stamped build keys', () {
      final attendance =
          block('match /attendance/{recordId}', 'match /location_requests');
      expect(attendance, contains("clientBuildOk('checkInClientBuild')"));
      expect(attendance, contains("clientBuildOk('checkOutClientBuild')"));
    });

    test('the floor reads only minimumBuild / forceUpdate of app_version', () {
      final fn = block('function clientBuildOk(field)', 'match /users/{uid}');
      expect(fn, contains('/system/app_version'));
      expect(fn, contains("get('minimumBuild', 0)"));
      expect(fn, contains("get('forceUpdate', true) == false"));
    });

    test('app_version is owner-write only (it gates every company)', () {
      final system = block('match /system/{docId}', 'match /tasks/{docId}');
      expect(system, contains("allow write: if docId == 'app_version' && isOwner();"));
      expect(system, isNot(contains('allow read, write: if isSignedIn();')));
    });

    test('assignedSiteIds: admin-managed, never self-editable', () {
      final protectedFn = block(
        'function touchesProtectedUserFields()',
        'function validAssignedSiteIds(d)',
      );
      expect(protectedFn, contains("('assignedSiteIds' in changed)"));
      final adminFn =
          block('function adminUserUpdateOk()', 'function firstBindingAllowed');
      expect(adminFn, contains("'assignedSiteIds'"));
      final createFn =
          block('function validUserCreate()', 'function adminUserUpdateOk()');
      expect(createFn, contains("'assignedSiteIds'"));
    });
  });

  group('ClientBuild stamp on attendance writes', () {
    test('falls back to the compile-time build number', () {
      expect(ClientBuild.value, AppConstants.appBuildNumber);
    });

    test('online check-out map carries exactly the allowlisted keys', () {
      ClientBuild.debugValue = 7;
      final map = AttendanceService.checkOutWriteMap(
        location: const GeoPoint(30.0, 31.0),
        photoUrl: null,
        siteId: 's1',
        siteName: 'HQ',
      );
      expect(map.keys.toSet(), AttendanceService.checkOutWriteKeys.toSet());
      expect(map['checkOutClientBuild'], 7);
    });

    test('offline check-in and check-out maps carry the build stamp', () {
      ClientBuild.debugValue = 9;
      final checkIn = FirestoreAttendanceTxStore.checkInFields(
        const PendingCheckIn(
          eventId: 'e1',
          ownerUid: 'u1',
          userName: 'Ali',
          department: 'IT',
          dayBucketMs: 0,
          eventTimeMs: 1000,
          latitude: 30,
          longitude: 31,
          siteId: 's1',
          siteName: 'HQ',
        ),
      );
      final checkOut = FirestoreAttendanceTxStore.checkOutFields(
        const PendingCheckOut(
          eventId: 'e2',
          ownerUid: 'u1',
          eventTimeMs: 2000,
          latitude: 30,
          longitude: 31,
          siteId: 's1',
          siteName: 'HQ',
        ),
      );
      expect(checkIn['checkInClientBuild'], 9);
      expect(checkOut['checkOutClientBuild'], 9);
      expect(checkOut.containsKey('checkInClientBuild'), isFalse);
    });
  });
}
