import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:attendance/features/auth/view/binding_invalidation_watcher.dart';

/// Fixed-id identity fake (same pattern as the other phase-2.1 tests).
class _FakeDevices extends DeviceIdentityProvider {
  _FakeDevices({this.id = 'android:abc123'});

  final String? id;

  @override
  Future<DeviceIdentity> current() async {
    if (id == null) throw AppException(message: 'no device');
    return DeviceIdentity(id: id!, label: 'Test device');
  }
}

/// Records navigation targets and answers with a blank page, so real
/// login/shell screens are never built.
class _RouteRecorder {
  final List<String> pushed = [];

  Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    pushed.add(settings.name!);
    return MaterialPageRoute<void>(
      builder: (_) => const SizedBox.shrink(),
      settings: settings,
    );
  }
}

UserModel profile() => UserModel(
      uid: 'emp-1',
      name: 'Sara',
      email: 'sara@company.com',
      phoneNumber: '01000000001',
      title: 'Rep',
      department: 'HR',
      role: 'employee',
      status: UserModel.statusActive,
      createdAt: Timestamp.now(),
      boundDeviceId: 'android:abc123',
    );

void main() {
  group('evaluateBindingFreshness (pure decision)', () {
    test('matching binding stays bound', () {
      expect(
        evaluateBindingFreshness(
          boundDeviceId: 'android:abc123',
          currentDeviceId: 'android:abc123',
        ),
        BindingFreshness.stillBound,
      );
    });

    test('different binding invalidates', () {
      expect(
        evaluateBindingFreshness(
          boundDeviceId: 'android:other',
          currentDeviceId: 'android:abc123',
        ),
        BindingFreshness.invalidated,
      );
    });

    test('null binding invalidates (admin unbind)', () {
      expect(
        evaluateBindingFreshness(
          boundDeviceId: null,
          currentDeviceId: 'android:abc123',
        ),
        BindingFreshness.invalidated,
      );
    });

    test('empty binding invalidates like null', () {
      expect(
        evaluateBindingFreshness(
          boundDeviceId: '',
          currentDeviceId: 'android:abc123',
        ),
        BindingFreshness.invalidated,
      );
    });
  });

  group('BindingInvalidationWatcher (widget)', () {
    late StreamController<BindingDocumentEvent> stream;
    late int clearCalls;
    late int signOutCalls;
    late List<String> orderLog;

    setUp(() {
      // Broadcast: the watcher may never attach (passive cases), so a
      // single-subscription controller would hang tearDown's close().
      stream = StreamController<BindingDocumentEvent>.broadcast();
      clearCalls = 0;
      signOutCalls = 0;
      orderLog = [];
    });

    tearDown(() async {
      if (!stream.isClosed) {
        await stream.close();
        await Future<void>.delayed(Duration.zero);
      }
    });

    Future<_RouteRecorder> pumpWatcher(
      WidgetTester tester, {
      _FakeDevices? devices,
      Future<String?> Function()? readFreshBinding,
    }) async {
      final recorder = _RouteRecorder();
      await tester.pumpWidget(
        MaterialApp(
          home: BindingInvalidationWatcher(
            user: profile(),
            bindingDataStream: stream.stream,
            deviceIds: devices ?? _FakeDevices(),
            clearSession: () async {
              clearCalls++;
              orderLog.add('clear');
            },
            signOut: () async {
              signOutCalls++;
              orderLog.add('signout');
            },
            readFreshBinding: readFreshBinding,
            // A Scaffold must exist beneath the watcher for the snack
            // bar path; in production the wrapped shell provides one.
            child: const Scaffold(body: SizedBox.expand()),
          ),
          onGenerateRoute: recorder.onGenerateRoute,
        ),
      );
      // initState resolves identity (microtask) then subscribes; two
      // pumps guarantee the listener is attached.
      await tester.pump();
      await tester.pump();
      return recorder;
    }

    /// Dispatches a foreground-resume transition to every lifecycle
    /// observer (the watcher among them) exactly as the engine does
    /// when the user brings the app/tab back from the background.
    void resumeApp(WidgetTester tester) {
      tester.binding
          .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    testWidgets('still-bound snapshot changes nothing', (tester) async {
      final recorder = await pumpWatcher(tester);
      stream.add(serverEvent(const {'boundDeviceId': 'android:abc123'}));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(recorder.pushed, isEmpty);
      expect(clearCalls, 0);
      expect(signOutCalls, 0);
    });

    testWidgets(
        'admin unbind (binding null) locks out: clear session, sign out, '
        'snack, login', (tester) async {
      final recorder = await pumpWatcher(tester);
      stream.add(serverEvent(null)); // profile document gone -> fail closed
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(orderLog, ['clear', 'signout'], reason: 'cache cleanup FIRST');
      expect(recorder.pushed.single, RouteName.login);
      expect(find.textContaining('link was reset'), findsOneWidget);
      // Let the snack bar timer finish so the test ends cleanly.
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets(
        'binding moved to another device locks out with the same flow',
        (tester) async {
      final recorder = await pumpWatcher(tester);
      stream.add(
        serverEvent(const {'boundDeviceId': 'android:other'}),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(orderLog, ['clear', 'signout']);
      expect(recorder.pushed.single, RouteName.login);
      await tester.pump(const Duration(seconds: 4)); // snack timer
    });

    testWidgets('stream errors are passive (never sign anyone out)',
        (tester) async {
      final recorder = await pumpWatcher(tester);
      stream.addError(StateError('firestore hiccup'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(recorder.pushed, isEmpty);
      expect(clearCalls, 0);
      expect(signOutCalls, 0);
    });

    testWidgets(
        'unreadable identity keeps the watcher passive even on a mismatched '
        'snapshot', (tester) async {
      final recorder = await pumpWatcher(
        tester,
        devices: _FakeDevices(id: null),
      );
      stream.add(serverEvent(const {'boundDeviceId': 'android:other'}));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(recorder.pushed, isEmpty);
      expect(clearCalls, 0);
      expect(signOutCalls, 0);
    });

    testWidgets(
        'cached snapshot with a cleared binding is passive: the fresh '
        'claim may not be reflected in the local view yet and acting on it '
        'would sign the newly bound session out in a loop (reported bug '
        'after administrator unbind)', (tester) async {
      final recorder = await pumpWatcher(tester);
      stream.add(cachedEvent(null));
      stream.add(cachedEvent(const {'boundDeviceId': 'android:other'}));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(recorder.pushed, isEmpty);
      expect(clearCalls, 0);
      expect(signOutCalls, 0);
    });

    testWidgets(
        'a server-confirmed cleared binding still invalidates after cached '
        'events were skipped', (tester) async {
      final recorder = await pumpWatcher(tester);
      // First event(s): stale local view (cache replying before the
      // server). The watcher must not act on these.
      stream.add(cachedEvent(null));
      // Then: server truth — the admin really did clear the binding.
      stream.add(serverEvent(null));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(orderLog, ['clear', 'signout']);
      expect(recorder.pushed.single, RouteName.login);
      await tester.pump(const Duration(seconds: 4)); // snack timer
    });

    testWidgets(
        'resume recheck with a server-confirmed cleared binding locks out '
        'INSTEAD of waiting for a manual refresh/kill (reported issue #3: '
        'backgrounded iOS PWA + Android freeze suspend the listener)',
        (tester) async {
      final recorder = await pumpWatcher(
        tester,
        readFreshBinding: () async => null,
      );
      resumeApp(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(orderLog, ['clear', 'signout']);
      expect(recorder.pushed.single, RouteName.login);
      expect(find.textContaining('link was reset'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4)); // snack timer
    });

    testWidgets(
        'resume recheck with a binding moved to another device locks out '
        'with the accurate moved message (not the reset wording)',
        (tester) async {
      final recorder = await pumpWatcher(
        tester,
        readFreshBinding: () async => 'android:other',
      );
      resumeApp(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(orderLog, ['clear', 'signout']);
      expect(recorder.pushed.single, RouteName.login);
      expect(find.textContaining('linked to another'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4)); // snack timer
    });

    testWidgets(
        'resume recheck that cannot confirm server truth stays passive '
        '(offline resume never signs anyone out)', (tester) async {
      final recorder = await pumpWatcher(
        tester,
        readFreshBinding: () async =>
            throw StateError('unreachable at resume'),
      );
      resumeApp(tester);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(recorder.pushed, isEmpty);
      expect(clearCalls, 0);
      expect(signOutCalls, 0);
    });

    testWidgets(
        'resume recheck with an unchanged binding works — a pure foreground '
        'return never disturbs a healthy session', (tester) async {
      final recorder = await pumpWatcher(
        tester,
        readFreshBinding: () async => 'android:abc123',
      );
      resumeApp(tester);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(recorder.pushed, isEmpty);
      expect(clearCalls, 0);
      expect(signOutCalls, 0);
    });
  });
}

/// Event as production maps it: server-confirmed snapshot.
BindingDocumentEvent serverEvent(Map<String, dynamic>? data) =>
    BindingDocumentEvent(data: data, fromCache: false);

/// Event as production maps it: local cache / latency-pending snapshot.
BindingDocumentEvent cachedEvent(Map<String, dynamic>? data) =>
    BindingDocumentEvent(data: data, fromCache: true);

