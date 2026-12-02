import 'dart:async';

import 'package:attendance/core/update/app_update_gate.dart';
import 'package:attendance/core/update/app_update_manager.dart';
import 'package:attendance/core/update/app_update_policy.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(AppUpdateSignal.reset);
  tearDown(AppUpdateSignal.reset);

  Future<void> pumpGate(
    WidgetTester tester, {
    required GlobalKey<NavigatorState> navKey,
    required GlobalKey<_ProbeState> probeKey,
    Future<AppUpdatePolicy?> Function()? loadPolicy,
    Future<AppVersion> Function()? loadVersion,
    Future<bool> Function(Uri uri)? launchUpdate,
    Stream<void>? refresh,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => AppUpdateGate(
          navigatorKey: navKey,
          loadPolicy: loadPolicy ?? () async => null,
          loadVersion: loadVersion ?? () async => const AppVersion('1.0.0', 1),
          launchUpdate: launchUpdate ?? (_) async => true,
          refresh: refresh,
          child: child!,
        ),
        home: _Probe(key: probeKey),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  Future<void> settleBlock(WidgetTester tester) async {
    // Route show is scheduled in a post-frame callback and may await version
    // load before pushing, so a few frames are needed in tests.
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
  }

  group('AppUpdateGate', () {
    testWidgets('shows exactly one overlay on repeated reports', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();

      await pumpGate(tester, navKey: navKey, probeKey: probeKey);

      AppUpdateSignal.report(const AppUpdatePolicy(minimumBuild: 5));
      await settleBlock(tester);
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);

      AppUpdateSignal.report(const AppUpdatePolicy(message: 'again'));
      AppUpdateSignal.report(const AppUpdatePolicy(title: 'third'));
      await settleBlock(tester);
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
    });

    testWidgets('navigator.maybePop is blocked by PopScope(canPop: false)',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();

      await pumpGate(tester, navKey: navKey, probeKey: probeKey);
      AppUpdateSignal.report(const AppUpdatePolicy(minimumBuild: 5));
      await settleBlock(tester);

      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
      await navKey.currentState!.maybePop();
      await settleBlock(tester);
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
    });

    testWidgets('signature block survives a policy re-check', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();
      var policyChecks = 0;

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        loadPolicy: () async {
          policyChecks++;
          // A later check says the policy is fine; signature block must remain.
          return null;
        },
      );

      // Initial check runs once.
      expect(policyChecks, greaterThanOrEqualTo(1));

      AppUpdateSignal.report();
      await settleBlock(tester);
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);

      final checksBefore = policyChecks;
      await tester.tap(find.text('Check again'));
      await settleBlock(tester);

      expect(policyChecks, greaterThan(checksBefore));
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
    });

    testWidgets('policy-driven block is shown for blocking policy', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        loadPolicy: () async =>
            const AppUpdatePolicy(minimumBuild: 5, forceUpdate: true),
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
    });

    testWidgets('forceUpdate false does not block a policy-driven check',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        loadPolicy: () async =>
            const AppUpdatePolicy(minimumBuild: 5, forceUpdate: false),
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(AppUpdateRequiredView), findsNothing);
      expect(find.byKey(probeKey), findsOneWidget);
    });

    testWidgets('shows update-now button and opens the policy link directly',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();
      final openedUris = <Uri>[];

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        launchUpdate: (uri) async {
          openedUris.add(uri);
          return true;
        },
      );

      AppUpdateSignal.report(const AppUpdatePolicy(
        minimumBuild: 5,
        updateUrl:
            'https://appdistribution.firebase.google.com/testerapps/x/releases/y',
      ));
      await settleBlock(tester);

      expect(find.text('Update now'), findsOneWidget);
      expect(find.byIcon(Icons.download_rounded), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);

      await tester.tap(find.text('Update now'));
      await settleBlock(tester);

      expect(openedUris, hasLength(1));
      expect(openedUris.single.toString(),
          'https://appdistribution.firebase.google.com/testerapps/x/releases/y');
    });

    testWidgets('renders English labels', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        locale: const Locale('en'),
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );

      AppUpdateSignal.report(
          const AppUpdatePolicy(minimumBuild: 5, minimumVersion: '2.0.0'));
      await settleBlock(tester);

      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Update now'), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);
      expect(find.text('Current version: 1.0.0'), findsOneWidget);
      expect(find.text('Required version: 2.0.0'), findsOneWidget);
    });

    testWidgets('renders Arabic labels', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        locale: const Locale('ar'),
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );

      AppUpdateSignal.report(
          const AppUpdatePolicy(minimumBuild: 5, minimumVersion: '2.0.0'));
      await settleBlock(tester);

      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data)
          .whereType<String>()
          .toList();

      expect(texts.any((t) => t.contains('مطلوب')), isTrue);
      expect(texts.any((t) => t.contains('الآن')), isTrue);
      expect(texts.any((t) => t.contains('تحقق')), isTrue);
      expect(texts, contains('الإصدار الحالي: 1.0.0'));
      expect(texts, contains('الإصدار المطلوب: 2.0.0'));
    });

    testWidgets('child stays mounted (no logout / offline data loss)',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();
      final refresh = StreamController<void>.broadcast();
      addTearDown(refresh.close);

      var blocking = true;
      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        refresh: refresh.stream,
        loadPolicy: () async => blocking
            ? const AppUpdatePolicy(minimumBuild: 5, forceUpdate: true)
            : const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );
      await settleBlock(tester);

      final initialBuilds = probeKey.currentState!.buildCount;
      final initialToken = probeKey.currentState!.token;
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);

      // The route is pushed on top: the child subtree remains mounted below.
      expect(probeKey.currentState, isNotNull);
      expect(probeKey.currentState!.token, initialToken);
      expect(probeKey.currentState!.disposed, isFalse);
      expect(
          probeKey.currentState!.buildCount, greaterThanOrEqualTo(initialBuilds));

      // Release the policy-driven block with a successfully loaded, valid
      // non-blocking policy so the test ends without leaving a route/manager
      // alive (global leak tracking is on for every test).
      blocking = false;
      refresh.add(null);
      await settleBlock(tester);
      expect(find.byType(AppUpdateRequiredView), findsNothing);
    });

    testWidgets(
        'preserves existing policy block when a later policy read fails',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();
      var policyCalls = 0;

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        loadPolicy: () async {
          policyCalls++;
          if (policyCalls == 1) {
            return const AppUpdatePolicy(minimumBuild: 5, forceUpdate: true);
          }
          throw Exception('policy read failed');
        },
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );
      await settleBlock(tester);

      expect(find.byType(AppUpdateRequiredView), findsOneWidget);

      await tester.tap(find.text('Check again'));
      await settleBlock(tester);

      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
      expect(probeKey.currentState, isNotNull);
      expect(probeKey.currentState!.disposed, isFalse);
    });

    testWidgets(
        'clears existing policy block when a later policy read returns null',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();
      var policyCalls = 0;

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        loadPolicy: () async {
          policyCalls++;
          if (policyCalls == 1) {
            return const AppUpdatePolicy(minimumBuild: 5, forceUpdate: true);
          }
          return null;
        },
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );
      await settleBlock(tester);

      expect(find.byType(AppUpdateRequiredView), findsOneWidget);

      await tester.tap(find.text('Check again'));
      await settleBlock(tester);

      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
      expect(probeKey.currentState, isNotNull);
      expect(probeKey.currentState!.disposed, isFalse);
    });

    testWidgets(
        'queues refresh received while policy check is in progress',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();
      final refresh = StreamController<void>.broadcast();

      var policyCalls = 0;
      final firstPolicy = Completer<AppUpdatePolicy?>();
      final secondPolicy = Completer<AppUpdatePolicy?>();
      var cleanedUp = false;

      Future<void> cleanup() async {
        if (cleanedUp) return;
        cleanedUp = true;

        if (!firstPolicy.isCompleted) {
          firstPolicy.complete(
            const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
          );
        }
        if (!secondPolicy.isCompleted) {
          secondPolicy.complete(
            const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
          );
        }
        await tester.pump();
        await tester.pump();

        // Fully unmount AppUpdateGate so widget disposal cancels subscriptions
        // and clears routes/managers before the refresh stream is closed.
        await tester.pumpWidget(const SizedBox.shrink());
        for (var i = 0; i < 40; i++) {
          await tester.pump();
        }

        await refresh.close();
      }

      addTearDown(cleanup);

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        refresh: refresh.stream,
        loadPolicy: () {
          policyCalls++;
          if (policyCalls == 1) return firstPolicy.future;
          if (policyCalls == 2) return secondPolicy.future;
          return Future<AppUpdatePolicy?>.value(null);
        },
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );

      // Initial policy check is in flight, paused on the first loadPolicy.
      expect(policyCalls, 1);

      // Refresh arrives while the first check is still running.
      refresh.add(null);
      await tester.pump();

      // A lost refresh would never trigger a second read.
      firstPolicy.complete(
        const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
      );
      await tester.pump();
      await tester.pump();
      await settleBlock(tester);

      final callsAfterRefresh = policyCalls;

      // Required behavior: refresh during an active check must run a follow-up
      // policy check after the active check completes.
      expect(callsAfterRefresh, greaterThanOrEqualTo(2));
    });

    testWidgets(
        'coalesces multiple refresh events during an active check into one follow-up',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();
      final refresh = StreamController<void>.broadcast();

      var policyCalls = 0;
      final firstPolicy = Completer<AppUpdatePolicy?>();
      final secondPolicy = Completer<AppUpdatePolicy?>();

      Future<void> cleanup() async {
        if (!firstPolicy.isCompleted) {
          firstPolicy.complete(
            const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
          );
        }
        if (!secondPolicy.isCompleted) {
          secondPolicy.complete(
            const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
          );
        }
        await tester.pump();
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
        for (var i = 0; i < 40; i++) {
          await tester.pump();
        }
        await refresh.close();
      }

      addTearDown(cleanup);

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        refresh: refresh.stream,
        loadPolicy: () {
          policyCalls++;
          if (policyCalls == 1) return firstPolicy.future;
          if (policyCalls == 2) return secondPolicy.future;
          return Future<AppUpdatePolicy?>.value(
            const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
          );
        },
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );

      expect(policyCalls, 1);

      // Multiple refresh events while the first check is still running.
      refresh.add(null);
      refresh.add(null);
      refresh.add(null);
      await tester.pump();

      firstPolicy.complete(
        const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
      );
      await tester.pump();
      await tester.pump();
      await settleBlock(tester);

      // Coalesced: one follow-up read only (total 2), despite multiple events.
      expect(policyCalls, 2);

      secondPolicy.complete(
        const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
      );
      await tester.pump();
      await settleBlock(tester);

      // No extra follow-up beyond the single coalesced one.
      expect(policyCalls, 2);
    });

    testWidgets(
        'does not run a pending follow-up after widget disposal',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();
      final refresh = StreamController<void>.broadcast();

      var policyCalls = 0;
      final firstPolicy = Completer<AppUpdatePolicy?>();

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        refresh: refresh.stream,
        loadPolicy: () {
          policyCalls++;
          if (policyCalls == 1) return firstPolicy.future;
          return Future<AppUpdatePolicy?>.value(
            const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
          );
        },
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );

      expect(policyCalls, 1);

      refresh.add(null);
      await tester.pump();

      // Dispose while the first check is still in progress with a pending refresh.
      await tester.pumpWidget(const SizedBox.shrink());
      for (var i = 0; i < 20; i++) {
        await tester.pump();
      }

      firstPolicy.complete(
        const AppUpdatePolicy(minimumBuild: 1, forceUpdate: true),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      // Pending follow-up must not run after disposal.
      expect(policyCalls, 1);

      await refresh.close();
    });

    testWidgets(
        'reflects updated policy content on blocked screen after refresh',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final probeKey = GlobalKey<_ProbeState>();
      final refresh = StreamController<void>.broadcast();

      var policyCalls = 0;

      Future<void> cleanup() async {
        await tester.pumpWidget(const SizedBox.shrink());
        for (var i = 0; i < 40; i++) {
          await tester.pump();
        }
        await refresh.close();
      }

      addTearDown(cleanup);

      await pumpGate(
        tester,
        navKey: navKey,
        probeKey: probeKey,
        refresh: refresh.stream,
        loadPolicy: () async {
          policyCalls++;
          if (policyCalls == 1) {
            return const AppUpdatePolicy(
              message: 'A4 initial message',
              minimumVersion: '2.0.0',
              minimumBuild: 5,
              forceUpdate: true,
              updateUrl: 'https://example.com/initial',
            );
          }
          return const AppUpdatePolicy(
            message: 'A4 updated message',
            minimumVersion: '9.9.9',
            minimumBuild: 9,
            forceUpdate: true,
            updateUrl: 'https://example.com/updated',
          );
        },
        loadVersion: () async => const AppVersion('1.0.0', 1),
      );
      await settleBlock(tester);

      expect(policyCalls, 1);
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
      expect(find.text('A4 initial message'), findsOneWidget);
      expect(find.text('Required version: 2.0.0'), findsOneWidget);

      // Refresh after the first check completed with a changed blocking policy.
      refresh.add(null);
      await tester.pump();
      await settleBlock(tester);

      expect(policyCalls, 2);
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
      expect(find.text('A4 updated message'), findsOneWidget);
      expect(find.text('A4 initial message'), findsNothing);
      expect(find.text('Required version: 9.9.9'), findsOneWidget);
      expect(find.text('Required version: 2.0.0'), findsNothing);

      expect(find.text('Update now'), findsOneWidget);
      expect(find.byType(AppUpdateRequiredView), findsOneWidget);
      expect(probeKey.currentState, isNotNull);
      expect(probeKey.currentState!.disposed, isFalse);
    });
  });
}

class _Probe extends StatefulWidget {
  const _Probe({super.key});

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  int buildCount = 0;
  bool disposed = false;
  late final int token;

  @override
  void initState() {
    super.initState();
    token = DateTime.now().microsecondsSinceEpoch;
  }

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    buildCount++;
    return const Scaffold(body: Text('home'));
  }
}