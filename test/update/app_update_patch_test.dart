import 'dart:async';

import 'package:attendance/core/update/app_update_detector.dart';
import 'package:attendance/core/update/app_update_gate.dart';
import 'package:attendance/core/update/app_update_policy.dart';
import 'package:attendance/core/update/shorebird_patch.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shorebird patches do not change the build number, so the gate compares
/// `minimumPatch` for the release at `minimumBuild` only.
void main() {
  group('AppUpdatePolicy.minimumPatch', () {
    const policy = AppUpdatePolicy(minimumBuild: 5, minimumPatch: 2);

    test('parses from the policy document, numbers as strings too', () {
      final parsed = AppUpdatePolicy.parse(
          {'minimumBuild': 5, 'minimumPatch': '2', 'forceUpdate': true})!;
      expect(parsed.minimumPatch, 2);
      expect(parsed, policy);
    });

    test('blocks the floor build on an older patch, patch-only', () {
      const v = AppVersion('1.0.4', 5, patch: 1);
      expect(policy.requiresPatch(v), isTrue);
      expect(policy.requiresPatchOnly(v), isTrue);
      expect(AppUpdateDetector.policyBlocks(policy, v), isTrue);
    });

    test('unpatched floor build is also patch-only', () {
      const v = AppVersion('1.0.4', 5, patch: 0);
      expect(policy.requiresPatchOnly(v), isTrue);
    });

    test('no code push (web/PWA) is never held to the patch floor', () {
      const v = AppVersion('1.0.4', 5);
      expect(policy.requiresPatch(v), isFalse);
      expect(policy.requiresUpdate(v), isFalse);
    });

    test('the required patch or newer passes', () {
      expect(policy.requiresUpdate(const AppVersion('1.0.4', 5, patch: 2)),
          isFalse);
      expect(policy.requiresUpdate(const AppVersion('1.0.4', 5, patch: 3)),
          isFalse);
    });

    test('an older build needs an APK, not a patch', () {
      const v = AppVersion('1.0.3', 4, patch: 9);
      expect(policy.requiresUpdate(v), isTrue);
      expect(policy.requiresPatch(v), isFalse);
      expect(policy.requiresPatchOnly(v), isFalse);
    });

    test('a newer build ignores the patch floor', () {
      expect(policy.requiresUpdate(const AppVersion('1.0.5', 6)), isFalse);
    });

    test('no minimumBuild means the patch floor is ignored', () {
      const p = AppUpdatePolicy(minimumVersion: '1.0.0', minimumPatch: 3);
      expect(p.requiresUpdate(const AppVersion('1.0.4', 5)), isFalse);
    });

    test('merge keeps the patch floor', () {
      final merged = const AppUpdatePolicy(updateUrl: 'https://x.test')
          .mergedWith(policy);
      expect(merged.minimumPatch, 2);
    });
  });

  group('AppUpdateRequiredView in patch mode', () {
    Future<void> pumpView(
      WidgetTester tester, {
      required AppVersion version,
      required Future<PatchDownloadResult> Function() download,
      List<Uri>? launched,
      Locale locale = const Locale('en'),
    }) async {
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppUpdateRequiredView(
          policy: const AppUpdatePolicy(
            minimumBuild: 5,
            minimumPatch: 2,
            updateUrl: 'https://appdistribution.firebase.google.com/x',
          ),
          currentVersion: version,
          downloadPatch: download,
          launchUpdate: (uri) async {
            launched?.add(uri);
            return true;
          },
        ),
      ));
      await tester.pump();
    }

    testWidgets('downloads on open and asks to reopen the app', (tester) async {
      var calls = 0;
      final done = Completer<PatchDownloadResult>();
      await pumpView(
        tester,
        version: const AppVersion('1.0.4', 5, patch: 1),
        download: () {
          calls++;
          return done.future;
        },
      );
      expect(calls, 1);
      expect(find.text('Update ready'), findsOneWidget);
      expect(find.textContaining('Downloading a required update'),
          findsOneWidget);

      done.complete(PatchDownloadResult.restartRequired);
      await tester.pump();
      expect(find.textContaining('Close the app completely'), findsOneWidget);
      expect(find.text('Close and reopen the app'), findsOneWidget);
    });

    testWidgets('a failed download offers a retry, never the APK link',
        (tester) async {
      final launched = <Uri>[];
      var calls = 0;
      await pumpView(
        tester,
        version: const AppVersion('1.0.4', 5, patch: 0),
        launched: launched,
        download: () async {
          calls++;
          return PatchDownloadResult.failed;
        },
      );
      await tester.pump();
      expect(find.textContaining('could not be downloaded'), findsOneWidget);

      await tester.tap(find.text('Update now'));
      await tester.pump();
      await tester.pump();
      expect(calls, 2);
      expect(launched, isEmpty);
    });

    testWidgets('Arabic copy is shown', (tester) async {
      await pumpView(
        tester,
        locale: const Locale('ar'),
        version: const AppVersion('1.0.4', 5, patch: 1),
        download: () async => PatchDownloadResult.restartRequired,
      );
      await tester.pump();
      expect(find.text('يوجد تحديث جاهز'), findsOneWidget);
      expect(find.text('أغلق التطبيق وافتحه مرة أخرى'), findsOneWidget);
    });

    testWidgets('an older build still gets the APK screen', (tester) async {
      final launched = <Uri>[];
      var calls = 0;
      await pumpView(
        tester,
        version: const AppVersion('1.0.3', 4),
        launched: launched,
        download: () async {
          calls++;
          return PatchDownloadResult.restartRequired;
        },
      );
      await tester.pump();
      expect(calls, 0);
      expect(find.text('Update required'), findsOneWidget);

      await tester.tap(find.text('Update now'));
      await tester.pump();
      expect(launched, hasLength(1));
    });
  });
}
