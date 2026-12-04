import 'dart:math' as math;

import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/features/face/core/antispoof.dart';
import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/core/face_pose.dart';
import 'package:attendance/features/face/flow/face_flow_controller.dart';
import 'package:attendance/features/face/view/face_check_screen.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_face_camera.dart';

/// Pushes [screen] and records what it pops.
class _Host extends StatefulWidget {
  const _Host(this.screen, this.onResult);
  final Widget screen;
  final void Function(Object?) onResult;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      key: const Key('open'),
      onPressed: () async {
        final r = await Navigator.of(
          context,
        ).push<Object?>(MaterialPageRoute(builder: (_) => widget.screen));
        widget.onResult(r);
      },
      child: const Text('open'),
    ),
  );
}

void main() {
  FaceFlowController flowFor(
    FakeFaceCamera cam, {
    Duration tick = Duration.zero,
  }) {
    final f = FaceFlowController(
      camera: cam,
      rng: math.Random(2),
      tick: tick,
      sampleGap: Duration.zero,
      poseTimeout: const Duration(milliseconds: 300),
      captureTimeout: const Duration(milliseconds: 300),
    );
    cam.follow(f);
    return f;
  }

  Future<List<Object?>> open(WidgetTester tester, Widget screen) async {
    final results = <Object?>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: _Host(screen, results.add),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return results;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('enroll: consent, guided poses, then saved and closed', (
    tester,
  ) async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
    List<(FacePose, List<double>)>? saved;
    final results = await open(
      tester,
      FaceCheckScreen.enroll(
        onEnrolled: (s) async => saved = s,
        cameraFactory: () => cam,
        flowFactory: (_) => flowFor(cam),
      ),
    );
    expect(find.text('Set up face check'), findsWidgets);
    expect(find.byKey(const Key('faceAvatarDemo')), findsOneWidget);
    await tester.tap(find.byKey(const Key('faceConsentAgree')));
    await settle(tester);
    expect(saved, hasLength(12));
    expect(results, [true]);
    expect(cam.stopped, isTrue);
  });

  testWidgets('enroll: a face that is never framed sees a retry', (
    tester,
  ) async {
    final cam = FakeFaceCamera(
      embeddings: [unitVector(0)],
      box: const FaceBox(left: 0, top: 0, width: 60, height: 70),
    );
    final results = await open(
      tester,
      FaceCheckScreen.enroll(
        onEnrolled: (_) async {},
        cameraFactory: () => cam,
        flowFactory: (_) => flowFor(cam),
      ),
    );
    await tester.tap(find.byKey(const Key('faceConsentAgree')));
    await settle(tester);
    expect(find.byKey(const Key('faceEnrollRetry')), findsOneWidget);
    expect(results, isEmpty);
  });

  testWidgets('enroll: shows what the camera sees, even when it sees nothing', (
    tester,
  ) async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)], blind: true);
    await open(
      tester,
      FaceCheckScreen.enroll(
        onEnrolled: (_) async {},
        cameraFactory: () => cam,
        flowFactory: (_) => flowFor(cam, tick: const Duration(milliseconds: 10)),
      ),
    );
    await tester.tap(find.byKey(const Key('faceConsentAgree')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.text('Put your face inside the circle'), findsOneWidget);
    expect(find.byKey(const Key('faceAvatarGuide')), findsOneWidget);
    final readout = tester.widget<Text>(find.byKey(const Key('faceReadout')));
    expect(readout.data, contains('0'));
    await tester.tap(find.byKey(const Key('faceCancel')));
    await settle(tester);
  });

  testWidgets('enroll: a camera that sees a face reports its angle', (
    tester,
  ) async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
    await open(
      tester,
      FaceCheckScreen.enroll(
        onEnrolled: (_) async {},
        cameraFactory: () => cam,
        flowFactory: (_) => flowFor(cam, tick: const Duration(milliseconds: 10)),
      ),
    );
    await tester.tap(find.byKey(const Key('faceConsentAgree')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    final readout = tester.widget<Text>(find.byKey(const Key('faceReadout')));
    expect(readout.data, contains('1'));
    expect(readout.data, contains('°'));
    await settle(tester);
  });

  testWidgets('verify: starts on its own and returns the match', (
    tester,
  ) async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
    final results = await open(
      tester,
      FaceCheckScreen.verify(
        policy: const FacePolicy(required: true),
        templates: [unitVector(0)],
        cameraFactory: () => cam,
        flowFactory: (_) => flowFor(cam),
      ),
    );
    await settle(tester);
    expect(results, hasLength(1));
    final r = results.single as FaceCheckResult;
    expect(r.verified, isTrue);
  });

  testWidgets('verify in block mode: a stranger gets nothing back', (
    tester,
  ) async {
    final cam = FakeFaceCamera(embeddings: [unitVector(9)]);
    final results = await open(
      tester,
      FaceCheckScreen.verify(
        policy: const FacePolicy(required: true, failMode: FaceFailMode.block),
        templates: [unitVector(0)],
        cameraFactory: () => cam,
        flowFactory: (_) => flowFor(cam),
      ),
    );
    await settle(tester);
    expect(results, [null]);
  });

  testWidgets('enroll: a camera that fails shows why and can retry', (
    tester,
  ) async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)], startFailures: 1);
    await open(
      tester,
      FaceCheckScreen.enroll(
        onEnrolled: (_) async {},
        cameraFactory: () => cam,
        flowFactory: (_) => flowFor(cam),
      ),
    );
    expect(find.textContaining('camera permission denied'), findsOneWidget);
    final retry = find.byKey(const Key('faceStartRetry'));
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pump(const Duration(milliseconds: 100));
    expect(cam.started, isTrue);
    final agree = tester.widget<FilledButton>(
      find.byKey(const Key('faceConsentAgree')),
    );
    expect(agree.onPressed, isNotNull);
  });

  testWidgets('cancel closes without a result', (tester) async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
    final results = await open(
      tester,
      FaceCheckScreen.enroll(
        onEnrolled: (_) async {},
        cameraFactory: () => cam,
        flowFactory: (_) => flowFor(cam),
      ),
    );
    await tester.tap(find.byKey(const Key('faceCancel')));
    await settle(tester);
    expect(results, [null]);
    expect(cam.stopped, isTrue);
  });
}
