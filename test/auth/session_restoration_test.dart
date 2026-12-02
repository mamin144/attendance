import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/test_app.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:attendance/features/auth/service/session_restoration.dart';
import 'package:attendance/features/auth/view/auth_gate_view.dart';

/// Fixed-id identity fake (same pattern as the sync engine's tests).
class _FakeDevices extends DeviceIdentityProvider {
  _FakeDevices({this.id = 'android:abc123'});

  final String? id;

  @override
  Future<DeviceIdentity> current() async {
    if (id == null) throw AppException(message: 'no device');
    return DeviceIdentity(id: id!, label: 'Test device');
  }
}

/// All [SessionRestorer] inputs as plain closures so every verdict path
/// is driven without Firebase, Firestore, or platform plugins.
class _Harness {
  String? restoredUid = 'emp-1';
  Object? uidError;
  String profileStatus = UserModel.statusActive;
  String? profileBoundDeviceId = 'android:abc123';
  Object? profileError;
  bool online = true;
  Object? connectivityError;
  String? deviceId = 'android:abc123';
  int signOutCalls = 0;

  UserModel profile() => UserModel(
        uid: 'emp-1',
        name: 'Sara',
        email: 'sara@company.com',
        phoneNumber: '01000000001',
        title: 'Rep',
        department: 'HR',
        role: 'employee',
        status: profileStatus,
        createdAt: Timestamp.now(),
        boundDeviceId: profileBoundDeviceId,
      );

  SessionRestorer build() => SessionRestorer(
        resolveCompany: readyCompany,
        readRestoredUid: () async {
          if (uidError != null) throw uidError!;
          return restoredUid;
        },
        readProfile: (uid) async {
          if (profileError != null) throw profileError!;
          return profile();
        },
        performSignOut: () async => signOutCalls++,
        deviceIds: _FakeDevices(id: deviceId),
        isConnected: () async {
          if (connectivityError != null) throw connectivityError!;
          return online;
        },
      );
}

/// Widget-test restorer that answers [restore] with a canned verdict,
/// so routing behavior is tested without Firebase. Unimplemented
/// members of the real class are delegated through noSuchMethod.
class _FakeRestorer implements SessionRestorer {
  _FakeRestorer(this.result);

  final SessionRestoreResult result;

  @override
  Future<SessionRestoreResult> restore() async => result;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records every navigation target and answers with a blank page, so
/// the REAL login/shell screens are never built in these tests.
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

void main() {
  group('SessionRestorer verdicts', () {
    test('no restored session -> signedOut, no sign-out, no reads', () async {
      final h = _Harness()..restoredUid = null;
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.signedOut);
      expect(result.user, isNull);
      expect(h.signOutCalls, 0);
    });

    test('empty restored uid behaves like signedOut', () async {
      final h = _Harness()..restoredUid = '';
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.signedOut);
      expect(h.signOutCalls, 0);
    });

    test('restored session while offline -> restoredOffline, session kept',
        () async {
      final h = _Harness()..online = false;
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.restoredOffline);
      expect(h.signOutCalls, 0);
      expect(result.user, isNull);
    });

    test('unknown connectivity is treated as offline (conservative)',
        () async {
      final h = _Harness()..connectivityError = StateError('probe failed');
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.restoredOffline);
      expect(h.signOutCalls, 0);
    });

    test('active profile with matching binding -> restored with user',
        () async {
      final result = await _Harness().build().restore();
      expect(result.verdict, SessionRestoreVerdict.restored);
      expect(result.user!.uid, 'emp-1');
      expect(result.user!.boundDeviceId, 'android:abc123');
      expect(result.message, isNull);
    });

    test('admin unbind (binding cleared) -> invalidated + signed out',
        () async {
      final h = _Harness()..profileBoundDeviceId = null;
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.invalidated);
      expect(result.message, SessionMessages.bindingReset);
      expect(h.signOutCalls, 1);
    });

    test('empty profile binding invalidates like a cleared binding', () async {
      final h = _Harness()..profileBoundDeviceId = '';
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.invalidated);
      expect(result.message, SessionMessages.bindingReset);
      expect(h.signOutCalls, 1);
    });

    test('binding moved to another device -> invalidated + signed out',
        () async {
      final h = _Harness()
        ..profileBoundDeviceId = 'android:other'
        ..deviceId = 'android:abc123';
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.invalidated);
      expect(result.message, SessionMessages.bindingOtherDevice);
      expect(h.signOutCalls, 1);
    });

    test('deactivated account -> invalidated with the login-time message',
        () async {
      final h = _Harness()..profileStatus = 'inactive';
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.invalidated);
      expect(result.message, contains('deactivated'));
      expect(h.signOutCalls, 1);
    });

    test('profile read failure -> failed, session kept (NO sign-out)',
        () async {
      final h = _Harness()..profileError = AppException(message: 'down');
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.failed);
      expect(result.message, SessionMessages.restoreCheckFailed);
      // NON-DESTRUCTIVE: a transient read failure must not destroy a
      // session that might be perfectly valid.
      expect(h.signOutCalls, 0);
    });

    test('identity read failure -> failed, session kept (NO sign-out)',
        () async {
      final h = _Harness()..deviceId = null;
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.failed);
      expect(result.message, SessionMessages.restoreCheckFailed);
      expect(h.signOutCalls, 0);
    });

    test('auth-state stream failure -> failed, session kept', () async {
      final h = _Harness()..uidError = StateError('auth not ready');
      final result = await h.build().restore();
      expect(result.verdict, SessionRestoreVerdict.failed);
      expect(result.message, SessionMessages.restoreCheckFailed);
      expect(h.signOutCalls, 0);
    });

    test('sign-out failure never blocks the invalidated verdict', () async {
      final h = _Harness()..profileBoundDeviceId = null;
      int attempted = 0;
      final restorer = SessionRestorer(
        resolveCompany: readyCompany,
        readRestoredUid: () async => 'emp-1',
        readProfile: (_) async => h.profile(),
        performSignOut: () async {
          attempted++;
          throw AppException(message: 'network gone');
        },
        deviceIds: _FakeDevices(),
        isConnected: () async => true,
      );
      final result = await restorer.restore();
      expect(result.verdict, SessionRestoreVerdict.invalidated);
      expect(result.message, SessionMessages.bindingReset);
      expect(attempted, 1);
    });
  });

  group('AuthGateView routing (widget)', () {
    Future<_RouteRecorder> pumpGate(
      WidgetTester tester,
      SessionRestorer restorer,
    ) async {
      final recorder = _RouteRecorder();
      await tester.pumpWidget(
        MaterialApp(
          home: AuthGateView(restorer: restorer),
          onGenerateRoute: recorder.onGenerateRoute,
        ),
      );
      // initState post-frame callback runs on the second pump; the
      // (microtask-only) restore completes on the third; navigation
      // transitions settle on the fourth. Never pumpAndSettle: the gate
      // shows an endless spinner by design.
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 400));
      return recorder;
    }

    testWidgets('restored verdict routes straight to the app shell',
        (tester) async {
      final profile = _Harness().profile();
      final recorder = await pumpGate(
        tester,
        _FakeRestorer(SessionRestoreResult.restored(profile)),
      );
      expect(recorder.pushed.single, RouteName.appShell);
    });

    testWidgets('signedOut verdict routes to the login form', (tester) async {
      final recorder = await pumpGate(
        tester,
        _FakeRestorer(const SessionRestoreResult.signedOut()),
      );
      expect(recorder.pushed.single, RouteName.login);
    });

    testWidgets('restoredOffline verdict routes to the login form',
        (tester) async {
      final recorder = await pumpGate(
        tester,
        _FakeRestorer(const SessionRestoreResult.restoredOffline()),
      );
      expect(recorder.pushed.single, RouteName.login);
    });

    testWidgets('invalidated verdict shows the message and routes to login',
        (tester) async {
      final recorder = await pumpGate(
        tester,
        _FakeRestorer(
          const SessionRestoreResult.invalidated(SessionMessages.bindingReset),
        ),
      );
      expect(recorder.pushed.single, RouteName.login);
      // The actionable reason is surfaced as a snack bar.
      expect(find.textContaining('link was reset'), findsOneWidget);
    });

    testWidgets('failed verdict shows the message and routes to login',
        (tester) async {
      final recorder = await pumpGate(
        tester,
        _FakeRestorer(
          const SessionRestoreResult.failed(
            SessionMessages.restoreCheckFailed,
          ),
        ),
      );
      expect(recorder.pushed.single, RouteName.login);
      expect(find.textContaining('Could not verify'), findsOneWidget);
    });
  });
}
