import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/flow/face_gate.dart';
import 'package:attendance/features/face/flow/punch_face_step.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_face_camera.dart';

void main() {
  const on = FacePolicy(required: true);
  const strict = FacePolicy(required: true, failMode: FaceFailMode.block);
  final verified = FaceCheckResult.fromOutcome(FaceOutcome.verified, 0.9);

  late List<String> calls;
  late List<String> notes;

  FacePunchStep step(
    FaceGatePlan plan, {
    List<List<double>>? enrolled,
    FaceCheckResult? verifyResult,
  }) => FacePunchStep(
    plan: (uid) async {
      calls.add('plan:$uid');
      return plan;
    },
    enroll: (context, uid) async {
      calls.add('enroll:$uid');
      return enrolled;
    },
    verify: (context, policy, templates) async {
      calls.add('verify:${templates.length}');
      return verifyResult;
    },
    notify: (context, text) => notes.add(text),
  );

  Future<FaceCheckResult?> run(WidgetTester tester, PunchFaceStep s) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    return s.run(ctx, uid: 'u1');
  }

  setUp(() {
    calls = [];
    notes = [];
  });

  test('warmUp prepares the face models ahead of the tap', () async {
    var warmed = 0;
    final s = FacePunchStep(
      plan: (_) async => const FaceGatePlan(FaceGateStep.skip, on),
      enroll: (_, _) async => null,
      verify: (_, _, _) async => null,
      warm: () async => warmed++,
    );
    await s.warmUp();
    expect(warmed, 1);
    // Without a warm-up hook it is a no-op.
    await step(const FaceGatePlan(FaceGateStep.skip, on)).warmUp();
  });

  testWidgets('no face check in the company: punch as before', (tester) async {
    final r = await run(tester, step(const FaceGatePlan(FaceGateStep.skip, on)));
    expect(r, FaceCheckResult.none);
    expect(calls, ['plan:u1']);
  });

  testWidgets('enrolled: verify against every template', (tester) async {
    final r = await run(
      tester,
      step(
        FaceGatePlan(FaceGateStep.verify, on, [unitVector(0), unitVector(1)]),
        verifyResult: verified,
      ),
    );
    expect(r, verified);
    expect(calls, ['plan:u1', 'verify:2']);
  });

  testWidgets('blocked or cancelled verification: no punch', (tester) async {
    final r = await run(
      tester,
      step(FaceGatePlan(FaceGateStep.verify, on, [unitVector(0)])),
    );
    expect(r, isNull);
  });

  testWidgets('first time: enroll, then verify with the new templates', (
    tester,
  ) async {
    final r = await run(
      tester,
      step(
        const FaceGatePlan(FaceGateStep.enroll, on),
        enrolled: [unitVector(0), unitVector(1), unitVector(2)],
        verifyResult: verified,
      ),
    );
    expect(r, verified);
    expect(calls, ['plan:u1', 'enroll:u1', 'verify:3']);
  });

  testWidgets('enrollment not finished: no punch', (tester) async {
    final r = await run(tester, step(const FaceGatePlan(FaceGateStep.enroll, on)));
    expect(r, isNull);
    expect(calls, ['plan:u1', 'enroll:u1']);
  });

  testWidgets('offline with nothing saved: review mode punches unverified', (
    tester,
  ) async {
    final r = await run(
      tester,
      step(const FaceGatePlan(FaceGateStep.unavailable, on)),
    );
    expect(r, FaceCheckResult.notMatched);
    expect(notes, hasLength(1));
  });

  testWidgets('offline with nothing saved: block mode refuses', (tester) async {
    final r = await run(
      tester,
      step(const FaceGatePlan(FaceGateStep.unavailable, strict)),
    );
    expect(r, isNull);
    expect(notes, hasLength(1));
  });

  testWidgets('NoFaceStep never asks for a face', (tester) async {
    expect(await run(tester, const NoFaceStep()), FaceCheckResult.none);
  });
}
