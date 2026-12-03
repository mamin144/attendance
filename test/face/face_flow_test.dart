import 'dart:math' as math;

import 'package:attendance/features/face/core/antispoof.dart';
import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/core/face_pose.dart';
import 'package:attendance/features/face/core/liveness.dart';
import 'package:attendance/features/face/flow/face_flow_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_face_camera.dart';

void main() {
  FaceFlowController flow(FakeFaceCamera cam, {math.Random? rng}) {
    final f = FaceFlowController(
      camera: cam,
      rng: rng ?? math.Random(1),
      tick: Duration.zero,
      sampleGap: Duration.zero,
      poseTimeout: const Duration(milliseconds: 300),
    );
    cam.follow(f);
    return f;
  }

  const policy = FacePolicy(required: true);

  group('enroll', () {
    test('front first, then every other direction, 3 samples each', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
      final f = flow(cam);
      await f.start();
      final samples = await f.enroll();
      expect(samples, hasLength(15));
      expect(f.samplesTotal, 15);
      expect(f.samplesTaken, 15);
      expect(samples!.take(3).map((s) => s.$1), everyElement(FacePose.front));
      expect(samples.map((s) => s.$1).toSet(), FacePose.values.toSet());
      for (final p in FacePose.values) {
        expect(samples.where((s) => s.$1 == p), hasLength(3));
      }
      // Each sample was taken while the head held that pose.
      expect(cam.poses, [for (final s in samples) s.$1]);
      expect(f.phase, FacePhase.done);
    });

    test('the side directions come in a random order', () async {
      Future<List<FacePose>> order(int seed) async {
        final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
        final f = flow(cam, rng: math.Random(seed));
        await f.start();
        final s = await f.enroll(perPose: 1);
        return [for (final x in s!) x.$1];
      }

      final orders = {for (var i = 0; i < 8; i++) (await order(i)).join()};
      expect(orders.length, greaterThan(1));
    });

    test('someone who never turns times out without samples', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], obedient: false);
      final f = flow(cam);
      await f.start();
      expect(await f.enroll(), isNull);
      expect(f.phase, FacePhase.failed);
      // The frontal samples were taken; the first turn never came.
      expect(cam.embedCalls, 3);
    });

    test('a face too far away is never sampled and gets a hint', () async {
      final cam = FakeFaceCamera(
        embeddings: [unitVector(0)],
        box: const FaceBox(left: 200, top: 280, width: 80, height: 96),
      );
      final f = flow(cam);
      final hints = <FaceHint>{};
      f.addListener(() => hints.add(f.hint));
      await f.start();
      expect(await f.enroll(), isNull);
      expect(cam.embedCalls, 0);
      expect(hints, contains(FaceHint.tooFar));
    });

    test('a photo or screen cannot enroll', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], realScore: 0.2);
      final f = flow(cam);
      await f.start();
      expect(await f.enroll(), isNull);
      expect(f.spoofSuspected, isTrue);
    });

    test('a second face stops the enrollment', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], twoFaces: true);
      final f = flow(cam);
      await f.start();
      expect(await f.enroll(), isNull);
      expect(cam.embedCalls, 0);
    });
  });

  group('verify', () {
    test('two different live movements, then the match', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
      final f = flow(cam);
      final kinds = <LivenessKind>[];
      f.addListener(() {
        final k = f.challengeKind;
        if (f.phase == FacePhase.liveness && k != null && !kinds.contains(k)) {
          kinds.add(k);
        }
      });
      await f.start();
      final r = await f.verify(policy: policy, templates: [unitVector(0)]);
      expect(r!.verified, isTrue);
      expect(r.score, closeTo(1, 1e-9));
      expect(kinds, hasLength(2));
      expect(cam.embedCalls, 1);
    });

    test('the best pose template counts', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(3)]);
      final f = flow(cam);
      await f.start();
      final r = await f.verify(
        policy: policy,
        templates: [unitVector(0), unitVector(3)],
      );
      expect(r!.verified, isTrue);
    });

    test('a different face is tried three times, then reviewed', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(5)]);
      final f = flow(cam);
      await f.start();
      final r = await f.verify(policy: policy, templates: [unitVector(0)]);
      expect(cam.embedCalls, FacePolicy.maxAttempts);
      expect(r!.verified, isFalse);
      expect(r.needsReview, isTrue);
      expect(r.method, 'onDeviceFace');
    });

    test('block mode: no punch after the last failure', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(5)]);
      final f = flow(cam);
      await f.start();
      final r = await f.verify(
        policy: const FacePolicy(required: true, failMode: FaceFailMode.block),
        templates: [unitVector(0)],
      );
      expect(r, isNull);
    });

    test('someone who does not move never gets compared', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], obedient: false);
      final f = flow(cam);
      await f.start();
      final r = await f.verify(policy: policy, templates: [unitVector(0)]);
      expect(cam.embedCalls, 0);
      expect(r!.verified, isFalse);
      expect(r.score, isNull);
    });

    test('a photo or screen (low real score) never verifies', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], realScore: 0.2);
      final f = flow(cam);
      await f.start();
      final r = await f.verify(policy: policy, templates: [unitVector(0)]);
      expect(r!.verified, isFalse);
      expect(r.needsReview, isTrue);
      expect(f.spoofSuspected, isTrue);
    });

    test('a second face fails liveness and is never embedded', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], twoFaces: true);
      final f = flow(cam);
      await f.start();
      final r = await f.verify(policy: policy, templates: [unitVector(0)]);
      expect(cam.embedCalls, 0);
      expect(r!.verified, isFalse);
      expect(r.score, isNull);
      expect(r.needsReview, isTrue);
    });
  });

  test('close stops the camera', () async {
    final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
    final f = flow(cam);
    await f.start();
    await f.close();
    expect(cam.stopped, isTrue);
  });
}
