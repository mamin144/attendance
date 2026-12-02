import 'dart:convert';

import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/update/app_update_policy.dart';
import 'package:flutter_test/flutter_test.dart';

/// The policy object is the only thing standing between a working app and a
/// wrong lockout, so its parser is tested against every shape an operator or a
/// future endpoint might realistically publish.
void main() {
  group('fromMap', () {
    test('reads camelCase keys', () {
      final policy = AppUpdatePolicy.fromMap({
        'title': 'Stop',
        'message': 'Install the new build',
        'releaseNotes': 'GPS fixes',
        'minimumVersion': '1.4.0',
        'minimumBuild': 14,
        'latestVersion': '1.5.0',
        'latestBuild': 15,
        'updateUrl': 'https://appdistribution.firebase.dev/i/abc',
        'forceUpdate': true,
      });

      expect(policy, isNotNull);
      expect(policy!.title, 'Stop');
      expect(policy.message, 'Install the new build');
      expect(policy.releaseNotes, 'GPS fixes');
      expect(policy.minimumVersion, '1.4.0');
      expect(policy.minimumBuild, 14);
      expect(policy.latestVersion, '1.5.0');
      expect(policy.latestBuild, 15);
      expect(policy.updateUrl, 'https://appdistribution.firebase.dev/i/abc');
      expect(policy.forceUpdate, isTrue);
    });

    test('reads snake_case keys and numeric strings', () {
      final policy = AppUpdatePolicy.fromMap({
        'min_version': '1.4.0',
        'minimum_build': '14',
        'latest_build': '15',
        'update_url': 'https://example.test/apk',
        'force_update': 'false',
        'release_notes': 'notes',
      });

      expect(policy!.minimumVersion, '1.4.0');
      expect(policy.minimumBuild, 14);
      expect(policy.latestBuild, 15);
      expect(policy.updateUrl, 'https://example.test/apk');
      expect(policy.forceUpdate, isFalse);
      expect(policy.releaseNotes, 'notes');
    });

    test('forceUpdate defaults to true when the field is missing', () {
      final policy = AppUpdatePolicy.fromMap({'minimumBuild': 9});
      expect(policy!.forceUpdate, isTrue);
    });

    test('an unrecognised map yields null instead of an empty policy', () {
      expect(AppUpdatePolicy.fromMap({'foo': 'bar'}), isNull);
      expect(AppUpdatePolicy.fromMap(const {}), isNull);
      expect(AppUpdatePolicy.fromMap(null), isNull);
    });

    test('blank strings are treated as absent', () {
      final policy = AppUpdatePolicy.fromMap({'minimumBuild': 4, 'title': '   '});
      expect(policy!.title, isNull);
      expect(policy.isEmpty, isFalse);
    });
  });

  group('parse', () {
    test('accepts an AppUpdatePolicy unchanged', () {
      const original = AppUpdatePolicy(minimumBuild: 3);
      expect(AppUpdatePolicy.parse(original), same(original));
    });

    test('decodes a JSON string', () {
      final policy = AppUpdatePolicy.parse(
        jsonEncode({'minimumBuild': 7, 'updateUrl': 'https://x.test'}),
      );
      expect(policy!.minimumBuild, 7);
      expect(policy.updateUrl, 'https://x.test');
    });

    test('decodes nested containers', () {
      for (final key in const [
        'details',
        'data',
        'error',
        'policy',
        'appUpdate',
        'payload',
        'body',
        'response',
      ]) {
        final policy = AppUpdatePolicy.parse({
          key: {'minimumBuild': 11},
        });
        expect(policy?.minimumBuild, 11, reason: 'nested under $key');
      }
    });

    test('decodes a JSON array by taking the first map', () {
      final policy = AppUpdatePolicy.parse(
        '[{"minimumVersion":"2.0.0"}]',
      );
      expect(policy!.minimumVersion, '2.0.0');
    });

    test('reads a FirebaseException-shaped object via details', () {
      final policy = AppUpdatePolicy.parse(
        _FakeFirebaseException(
          details: '{"minimumBuild": 12, "updateUrl": "https://f.test"}',
        ),
      );
      expect(policy!.minimumBuild, 12);
      expect(policy.updateUrl, 'https://f.test');
    });

    test('never throws on arbitrary material', () {
      expect(AppUpdatePolicy.parse(null), isNull);
      expect(AppUpdatePolicy.parse(42), isNull);
      expect(AppUpdatePolicy.parse('plain text'), isNull);
      expect(AppUpdatePolicy.parse('{not json'), isNull);
      expect(AppUpdatePolicy.parse(Object()), isNull);
    });
  });

  group('hasRequirement / requiresUpdate', () {
    const current = AppVersion('1.0.0', 1);

    test('a message-only policy carries no floor', () {
      const policy = AppUpdatePolicy(message: 'Please update');
      expect(policy.hasRequirement, isFalse);
      expect(policy.requiresUpdate(current), isFalse);
    });

    test('a zero minimumBuild is not a floor', () {
      const policy = AppUpdatePolicy(minimumBuild: 0);
      expect(policy.hasRequirement, isFalse);
      expect(policy.requiresUpdate(current), isFalse);
    });

    test('build number decides when both are supplied', () {
      const policy = AppUpdatePolicy(minimumVersion: '0.9.0', minimumBuild: 5);
      expect(policy.requiresUpdate(current), isTrue);
    });

    test('an old build is rejected, a current build is not', () {
      const floor = AppUpdatePolicy(minimumBuild: 5);
      expect(floor.requiresUpdate(const AppVersion('1.0.0', 4)), isTrue);
      expect(floor.requiresUpdate(const AppVersion('1.0.0', 5)), isFalse);
      expect(floor.requiresUpdate(const AppVersion('1.0.0', 6)), isFalse);
    });

    test('an unknown local build (0) is never rejected by build number', () {
      const floor = AppUpdatePolicy(minimumBuild: 5);
      expect(floor.requiresUpdate(const AppVersion('1.0.0', 0)), isFalse);
    });

    test('version name decides when no build floor exists', () {
      const floor = AppUpdatePolicy(minimumVersion: '1.4.0');
      expect(floor.requiresUpdate(const AppVersion('1.3.9', 1)), isTrue);
      expect(floor.requiresUpdate(const AppVersion('1.4.0', 1)), isFalse);
      expect(floor.requiresUpdate(const AppVersion('1.10.0', 1)), isFalse);
    });
  });

  group('compareVersionNames', () {
    test('compares numerically, not lexicographically', () {
      expect(compareVersionNames('1.10.0', '1.9.9'), 1);
      expect(compareVersionNames('1.9.9', '1.10.0'), -1);
      expect(compareVersionNames('2', '2.0.0'), 0);
      expect(compareVersionNames('1.0.1', '1.0.0'), 1);
    });

    test('ignores non-numeric suffixes', () {
      expect(compareVersionNames('1.2.0-beta', '1.2.0'), 0);
      expect(compareVersionNames('1.2.0+7', '1.2.0'), 0);
    });
  });

  group('mergedWith', () {
    test('fills nulls but never overwrites existing values', () {
      const rich = AppUpdatePolicy(
        minimumBuild: 8,
        updateUrl: 'https://kept.test',
        message: 'kept',
      );
      const thin = AppUpdatePolicy(
        minimumBuild: 99,
        updateUrl: 'https://dropped.test',
        title: 'added',
      );

      final merged = rich.mergedWith(thin);
      expect(merged.minimumBuild, 8);
      expect(merged.updateUrl, 'https://kept.test');
      expect(merged.message, 'kept');
      expect(merged.title, 'added');
    });

    test('merging null is a no-op', () {
      const policy = AppUpdatePolicy(minimumBuild: 3);
      expect(policy.mergedWith(null), same(policy));
    });

    test('forceUpdate stays true if either side says so', () {
      const soft = AppUpdatePolicy(forceUpdate: false, minimumBuild: 3);
      const hard = AppUpdatePolicy(forceUpdate: true);
      expect(soft.mergedWith(hard).forceUpdate, isTrue);
      expect(hard.mergedWith(soft).forceUpdate, isTrue);
    });
  });

  group('display helpers', () {
    test('prefer the requirement, fall back to latest', () {
      const both = AppUpdatePolicy(
        minimumVersion: '2.0.0',
        latestVersion: '2.1.0',
        minimumBuild: 20,
        latestBuild: 21,
      );
      expect(both.displayRequiredVersion, '2.0.0');
      expect(both.displayRequiredBuild, 20);

      const latestOnly = AppUpdatePolicy(
        latestVersion: '2.1.0',
        latestBuild: 21,
      );
      expect(latestOnly.displayRequiredVersion, '2.1.0');
      expect(latestOnly.displayRequiredBuild, 21);
    });
  });

  group('resolveUpdateUri', () {
    test('keeps a valid https link', () {
      final uri = resolveUpdateUri('https://appdistribution.firebase.dev/i/abc');
      expect(uri.host, 'appdistribution.firebase.dev');
      expect(uri.scheme, 'https');
    });

    test('keeps a valid http link', () {
      expect(resolveUpdateUri('http://example.test/a.apk').scheme, 'http');
    });

    test('falls back for missing, blank and malformed values', () {
      final fallback = Uri.parse(AppConstants.updatePortalUrl);
      for (final raw in const [null, '', '   ', 'not a url', 'https://']) {
        final uri = resolveUpdateUri(raw);
        expect(uri.scheme, fallback.scheme, reason: 'input: $raw');
        expect(uri.host, fallback.host, reason: 'input: $raw');
      }
    });

    test('refuses non-web schemes', () {
      for (final raw in const [
        'market://details?id=com.example.attendance',
        'file:///sdcard/evil.apk',
        'intent://x#Intent;end',
        'javascript:alert(1)',
      ]) {
        expect(
          resolveUpdateUri(raw).host,
          Uri.parse(AppConstants.updatePortalUrl).host,
          reason: 'input: $raw',
        );
      }
    });
  });
}

class _FakeFirebaseException implements Exception {
  _FakeFirebaseException({this.details});

  final Object? details;

  @override
  String toString() => 'FirebaseException';
}
