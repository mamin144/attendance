import 'dart:math' as math;

import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/core/liveness.dart';
import 'package:attendance/features/face/flow/face_flow_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_face_camera.dart';


void main() {
  FaceFlowController flow(FakeFaceCamera cam) => FaceFlowController(
    camera: cam,
    // Always a blink: the fake camera plays blinks.
    challenge: (_) => LivenessKind.blink,
    rng: math.Random(1),
    tick: Duration.zero,
    sampleGap: Duration.zero,
  );

  test('enroll: liveness then the requested number of samples', () async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0), unitVector(0), unitVector(0)]);
    final f = flow(cam);
    await f.start();
    final samples = await f.enroll(samples: 3);
    expect(samples, hasLength(3));
    expect(cam.started, isTrue);
    await f.close();
    expect(cam.stopped, isTrue);
  });

  test('verify: the same face matches on the first attempt', () async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
    final f = flow(cam);
    await f.start();
    final r = await f.verify(policy: const FacePolicy(required: true), templates: [unitVector(0)]);
    expect(r!.verified, isTrue);
    expect(r.score, closeTo(1, 1e-9));
    expect(cam.embedCalls, 1);
  });

  test('verify: a different face is tried three times, then reviewed', () async {
    final cam = FakeFaceCamera(embeddings: [unitVector(5)]);
    final f = flow(cam);
    await f.start();
    final r = await f.verify(policy: const FacePolicy(required: true), templates: [unitVector(0)]);
    expect(cam.embedCalls, FacePolicy.maxAttempts);
    expect(r!.verified, isFalse);
    expect(r.needsReview, isTrue);
    expect(r.method, 'onDeviceFace');
  });

  test('verify in block mode: no punch after the last failure', () async {
    final cam = FakeFaceCamera(embeddings: [unitVector(5)]);
    final f = flow(cam);
    await f.start();
    final r = await f.verify(
      policy: const FacePolicy(required: true, failMode: FaceFailMode.block),
      templates: [unitVector(0)],
    );
    expect(r, isNull);
  });

  test('a photo or screen (low real score) never verifies', () async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)], realScore: 0.2);
    final f = flow(cam);
    await f.start();
    final r = await f.verify(
      policy: const FacePolicy(required: true),
      templates: [unitVector(0)],
    );
    expect(r!.verified, isFalse);
    expect(r.needsReview, isTrue);
    expect(f.spoofSuspected, isTrue);
  });

  test('a photo or screen cannot enroll', () async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)], realScore: 0.2);
    final f = flow(cam);
    await f.start();
    expect(await f.enroll(samples: 3), isNull);
    expect(f.spoofSuspected, isTrue);
  });

  test('a second face fails liveness and is never embedded', () async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)], twoFaces: true);
    final f = flow(cam);
    await f.start();
    final r = await f.verify(policy: const FacePolicy(required: true), templates: [unitVector(0)]);
    expect(cam.embedCalls, 0);
    expect(r!.verified, isFalse);
    expect(r.score, isNull);
    expect(r.needsReview, isTrue);
  });
}
