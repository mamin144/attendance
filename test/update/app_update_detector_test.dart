import 'package:attendance/core/update/app_update_detector.dart';
import 'package:attendance/core/update/app_update_policy.dart';
import 'package:flutter_test/flutter_test.dart';

/// The detector decides whether an employee gets locked out of a working app,
/// so both directions matter:
///
/// * every phrase a future backend could plausibly emit must match, and
/// * ordinary failures must never match.
void main() {
  group('looksLikeUpdateRequired — true positives', () {
    const phrases = [
      'app update required',
      'APP_UPDATE_REQUIRED',
      'appUpdateRequired',
      'This build is rejected: APP_UPDATE_REQUIRED',
      'App must be updated',
      'app must update before continuing',
      'Upgrade required',
      'client outdated',
      'clientOutdated',
      'client version outdated',
      'version unsupported',
      'versionUnsupported',
      'unsupported app version',
      'unsupported client version',
      'force update required',
      'forceUpdate required',
      'update required to continue',
      'minimum version not met',
    ];

    for (final phrase in phrases) {
      test('matches "$phrase"', () {
        expect(
          AppUpdateDetector.looksLikeUpdateRequired(text: phrase),
          isTrue,
          reason: phrase,
        );
      });
    }

    test('matches a Firebase failed-precondition style body', () {
      expect(
        AppUpdateDetector.looksLikeUpdateRequired(
          text: '{"error":{"status":"FAILED_PRECONDITION",'
              '"message":"APP_UPDATE_REQUIRED","details":{}}}',
        ),
        isTrue,
      );
    });

    test('matches the 426 code on its own', () {
      expect(AppUpdateDetector.looksLikeUpdateRequired(code: '426'), isTrue);
      expect(AppUpdateDetector.looksLikeUpdateRequired(code: ' 426 '), isTrue);
    });

    test('matches an update-required code', () {
      expect(
        AppUpdateDetector.looksLikeUpdateRequired(code: 'APP_UPDATE_REQUIRED'),
        isTrue,
      );
      expect(
        AppUpdateDetector.looksLikeUpdateRequired(code: 'update-required'),
        isTrue,
      );
    });

    test('matches 426 only when it is framed as an HTTP status', () {
      for (final text in const [
        'HTTP 426 Upgrade Required',
        'http:426',
        'status=426',
        'status 426',
        'statusCode 426',
        'StatusCode:426',
        'code: 426',
        'status_code=426',
      ]) {
        expect(
          AppUpdateDetector.looksLikeUpdateRequired(text: text),
          isTrue,
          reason: text,
        );
      }
    });

    test('matches a 426 inside a JSON body wrapped in other keys', () {
      expect(
        AppUpdateDetector.looksLikeUpdateRequired(
          text: 'ServerException: {"statusCode":426,"body":"{}"}',
        ),
        isTrue,
      );
    });
  });

  group('looksLikeUpdateRequired — false positives that must not match', () {
    test('nothing at all', () {
      expect(AppUpdateDetector.looksLikeUpdateRequired(), isFalse);
      expect(AppUpdateDetector.looksLikeUpdateRequired(text: ''), isFalse);
      expect(AppUpdateDetector.looksLikeUpdateRequired(text: '   '), isFalse);
      expect(AppUpdateDetector.looksLikeUpdateRequired(code: ''), isFalse);
      expect(AppUpdateDetector.looksLikeUpdateRequired(code: null), isFalse);
    });

    test('ordinary profile / record failures', () {
      for (final text in const [
        'Failed to update profile',
        'profile update failed',
        'Could not update the record',
        'update failed, please retry',
        'Updating attendance record',
        'device update pending',
      ]) {
        expect(
          AppUpdateDetector.looksLikeUpdateRequired(text: text),
          isFalse,
          reason: text,
        );
      }
    });

    test('a bare 426 is not a status', () {
      expect(
        AppUpdateDetector.looksLikeUpdateRequired(text: 'employee 426 not found'),
        isFalse,
      );
      expect(
        AppUpdateDetector.looksLikeUpdateRequired(text: 'Distance: 426 meters'),
        isFalse,
      );
      expect(AppUpdateDetector.looksLikeUpdateRequired(code: '4260'), isFalse);
      expect(AppUpdateDetector.looksLikeUpdateRequired(code: '1426'), isFalse);
    });

    test('unrelated files and permissions', () {
      for (final text in const [
        'Unsupported file type',
        'unsupported image format',
        'permission-denied',
        'Missing or insufficient permissions',
        'network-request-failed',
        'unavailable: client is offline',
        'version 426 of the schema',
      ]) {
        expect(
          AppUpdateDetector.looksLikeUpdateRequired(text: text),
          isFalse,
          reason: text,
        );
      }
    });

    test('a status code other than 426 does not match', () {
      for (final text in const [
        'HTTP 400 Bad Request',
        'status=403',
        'statusCode 500',
        'code: 404',
        'http 4260',
      ]) {
        expect(
          AppUpdateDetector.looksLikeUpdateRequired(text: text),
          isFalse,
          reason: text,
        );
      }
    });

    test('a code alone never looks up the text', () {
      expect(
        AppUpdateDetector.looksLikeUpdateRequired(
          code: 'failed-precondition',
          text: 'network error',
        ),
        isFalse,
      );
    });
  });

  group('policyBlocks', () {
    const current = AppVersion('1.0.0', 1);

    test('null policy never blocks', () {
      expect(AppUpdateDetector.policyBlocks(null, current), isFalse);
    });

    test('a policy without a floor never blocks', () {
      expect(
        AppUpdateDetector.policyBlocks(
          const AppUpdatePolicy(message: 'Please update'),
          current,
        ),
        isFalse,
      );
      expect(
        AppUpdateDetector.policyBlocks(
          const AppUpdatePolicy(minimumBuild: 0),
          current,
        ),
        isFalse,
      );
    });

    test('forceUpdate must not be explicitly false', () {
      expect(
        AppUpdateDetector.policyBlocks(
          const AppUpdatePolicy(minimumBuild: 5, forceUpdate: false),
          current,
        ),
        isFalse,
      );
      expect(
        AppUpdateDetector.policyBlocks(
          const AppUpdatePolicy(minimumBuild: 5),
          current,
        ),
        isTrue,
      );
    });

    test('an older build blocks, a newer one does not', () {
      expect(
        AppUpdateDetector.policyBlocks(
          const AppUpdatePolicy(minimumBuild: 2),
          current,
        ),
        isTrue,
      );
      expect(
        AppUpdateDetector.policyBlocks(
          const AppUpdatePolicy(minimumBuild: 1),
          current,
        ),
        isFalse,
      );
      expect(
        AppUpdateDetector.policyBlocks(
          const AppUpdatePolicy(minimumVersion: '1.5.0'),
          current,
        ),
        isTrue,
      );
      expect(
        AppUpdateDetector.policyBlocks(
          const AppUpdatePolicy(minimumVersion: '0.9.0'),
          current,
        ),
        isFalse,
      );
    });
  });
}
