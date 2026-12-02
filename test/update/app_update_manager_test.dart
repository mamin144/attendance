import 'package:attendance/core/update/app_update_manager.dart';
import 'package:attendance/core/update/app_update_policy.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// The signal is the only bridge between a plain error string and the blocking
/// screen, and the manager is what the gate listens to. Both are pure Dart, so
/// they are tested without any widget tree.
void main() {
  setUp(AppUpdateSignal.reset);
  tearDown(AppUpdateSignal.reset);

  group('AppUpdateSignal', () {
    test('delivers straight to an attached sink', () {
      final received = <AppUpdatePolicy?>[];
      AppUpdateSignal.attach(received.add);

      const policy = AppUpdatePolicy(minimumBuild: 5);
      AppUpdateSignal.report(policy);

      expect(received, hasLength(1));
      expect(received.single, same(policy));
    });

    test('a rejection without a payload still survives until a gate attaches',
        () {
      // This is the important case: the server said "no" but nothing was
      // parseable, so there is no object to replay. The block itself must not
      // be lost.
      AppUpdateSignal.report();

      var calls = 0;
      AppUpdatePolicy? payload;
      AppUpdateSignal.attach((policy) {
        calls++;
        payload = policy;
      });

      expect(calls, 1);
      expect(payload, isNull);
    });

    test('pending payloads replay once, merged', () {
      AppUpdateSignal.report(const AppUpdatePolicy(minimumBuild: 4));
      AppUpdateSignal.report(const AppUpdatePolicy(message: 'Install it'));

      final received = <AppUpdatePolicy?>[];
      AppUpdateSignal.attach(received.add);

      expect(received, hasLength(1));
      expect(received.single!.minimumBuild, 4);
      expect(received.single!.message, 'Install it');

      // Replaying is one-shot: a second gate must not receive the old block.
      AppUpdateSignal.report(const AppUpdatePolicy(minimumBuild: 9));
      final second = <AppUpdatePolicy?>[];
      AppUpdateSignal.attach(second.add);
      expect(second, isEmpty);
    });

    test('detach only removes the identical sink', () {
      final first = <AppUpdatePolicy?>[];
      final second = <AppUpdatePolicy?>[];
      void firstSink(AppUpdatePolicy? policy) => first.add(policy);
      void secondSink(AppUpdatePolicy? policy) => second.add(policy);

      AppUpdateSignal.attach(firstSink);
      AppUpdateSignal.attach(secondSink);

      // A late dispose of an older gate must not unsubscribe the live one.
      AppUpdateSignal.detach(firstSink);
      AppUpdateSignal.report(const AppUpdatePolicy(minimumBuild: 2));

      expect(second, hasLength(1));
      expect(first, isEmpty);
    });

    test('reset clears both the sink and any pending block', () {
      AppUpdateSignal.report(const AppUpdatePolicy(minimumBuild: 6));
      AppUpdateSignal.reset();

      var calls = 0;
      AppUpdateSignal.attach((_) => calls++);
      expect(calls, 0);
    });
  });

  group('AppUpdateManager', () {
    test('starts unblocked with no policy', () {
      final manager = AppUpdateManager();
      addTearDown(manager.dispose);

      expect(manager.isBlocked, isFalse);
      expect(manager.policy, isNull);
    });

    test('report blocks and notifies once', () {
      final manager = AppUpdateManager();
      addTearDown(manager.dispose);
      var notifications = 0;
      manager.addListener(() => notifications++);

      manager.report(const AppUpdatePolicy(minimumBuild: 3));
      expect(manager.isBlocked, isTrue);
      expect(manager.policy!.minimumBuild, 3);
      expect(notifications, 1);

      // An identical repeat is a no-op: the employee must not see the screen
      // rebuilt or a second route pushed.
      manager.report(const AppUpdatePolicy(minimumBuild: 3));
      expect(notifications, 1);
    });

    test('a richer later payload notifies and preserves earlier values', () {
      final manager = AppUpdateManager();
      addTearDown(manager.dispose);
      var notifications = 0;
      manager.addListener(() => notifications++);

      manager.report(const AppUpdatePolicy(updateUrl: 'https://kept.test'));
      manager.report(const AppUpdatePolicy(minimumBuild: 7));

      expect(notifications, 2);
      expect(manager.policy!.updateUrl, 'https://kept.test');
      expect(manager.policy!.minimumBuild, 7);
    });

    test('report(null) blocks without inventing a policy', () {
      final manager = AppUpdateManager();
      addTearDown(manager.dispose);
      var notifications = 0;
      manager.addListener(() => notifications++);

      manager.report(null);

      expect(manager.isBlocked, isTrue);
      expect(manager.policy, isNull);
      expect(notifications, 1);

      manager.report(null);
      expect(notifications, 1);
    });

    test('clear releases the block and notifies once', () {
      final manager = AppUpdateManager();
      addTearDown(manager.dispose);
      manager.report(const AppUpdatePolicy(minimumBuild: 3));

      var notifications = 0;
      manager.addListener(() => notifications++);

      manager.clear();
      expect(manager.isBlocked, isFalse);
      expect(manager.policy, isNull);
      expect(notifications, 1);

      // Clearing an already-clear manager is silent.
      manager.clear();
      expect(notifications, 1);
    });
  });

  group('friendlyErrorMessage', () {
    late List<AppUpdatePolicy?> reported;
    late void Function(AppUpdatePolicy?) sink;

    setUp(() {
      reported = <AppUpdatePolicy?>[];
      sink = reported.add;
      AppUpdateSignal.attach(sink);
    });

    test('returns the safe update message and never raw material', () {
      final message = friendlyErrorMessage(
        Exception('{"error":"APP_UPDATE_REQUIRED","status":426,'
            '"updateUrl":"https://appdistribution.firebase.dev/i/abc"}'),
      );

      expect(message, kAppUpdateRequiredMessage);
      for (final raw in const [
        '426',
        'APP_UPDATE_REQUIRED',
        'http',
        '{',
        'appdistribution',
        'Exception',
      ]) {
        expect(message.contains(raw), isFalse, reason: raw);
      }
      expect(reported, hasLength(1));
      expect(reported.single!.updateUrl, 'https://appdistribution.firebase.dev/i/abc');
    });

    test('reads the code of an AppException and keeps its payload', () {
      final error = AppException(
        message: 'rejected',
        code: '426',
        originalException: '{"minimumBuild":12}',
      );

      expect(friendlyErrorMessage(error), kAppUpdateRequiredMessage);
      expect(reported.single!.minimumBuild, 12);
    });

    test('an AppException with no original exception still blocks', () {
      final error = AppException(message: 'APP_UPDATE_REQUIRED', code: '426');

      expect(friendlyErrorMessage(error), kAppUpdateRequiredMessage);
      expect(reported, hasLength(1));
      expect(reported.single, isNull);
    });

    test('unrelated errors are untouched and raise no signal', () {
      expect(
        friendlyErrorMessage(AppException(message: 'Custom failure')),
        'Custom failure',
      );
      expect(
        friendlyErrorMessage(Exception('Failed to update profile'))
            .contains(kAppUpdateRequiredMessage),
        isFalse,
      );
      expect(reported, isEmpty);
    });
  });
}

/// Keeps `debugPrint` out of the analyser's unused-import list while also
/// documenting that nothing in this suite prints employee data.
void _unused() => debugPrint('');
