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
    test('front first (6), then left and right (3 each)', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
      final f = flow(cam);
      await f.start();
      final samples = await f.enroll();
      expect(samples, hasLength(12));
      expect(f.samplesTotal, 12);
      expect(f.samplesTaken, 12);
      expect(samples!.take(6).map((s) => s.$1), everyElement(FacePose.front));
      expect(samples.where((s) => s.$1 == FacePose.left), hasLength(3));
      expect(samples.where((s) => s.$1 == FacePose.right), hasLength(3));
      // Each sample was taken while the head held that pose.
      expect(cam.poses, [for (final s in samples) s.$1]);
      expect(f.phase, FacePhase.done);
    });

    test('a face whose nose sits low can still enroll fully', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], restPitch: -14);
      final f = flow(cam);
      await f.start();
      expect(await f.enroll(), hasLength(12));
    });

    test('first turn to either side, then the other side', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
      final f = flow(cam);
      final stages = <(bool, FacePose?)>[];
      f.addListener(() {
        if (f.phase == FacePhase.posing) stages.add((f.anySide, f.targetPose));
      });
      await f.start();
      final s = await f.enroll(
        plan: const {FacePose.front: 1, FacePose.left: 1, FacePose.right: 1},
      );
      // The person picked their left first, so the second turn is right.
      expect([for (final x in s!) x.$1], [
        FacePose.front,
        FacePose.left,
        FacePose.right,
      ]);
      expect(stages, contains((true, null)));
      expect(f.sideStage, 2);
    });

    test('a turn that is too small is told to turn more', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], turn: 7);
      final f = flow(cam);
      final advice = <FaceAdvice>{};
      f.addListener(() => advice.add(f.advice));
      await f.start();
      await f.enroll(
        plan: const {FacePose.front: 1, FacePose.left: 1, FacePose.right: 1},
      );
      expect(advice, contains(FaceAdvice.turnMore));
    });

    test('a good turn is told to hold still', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
      final f = flow(cam);
      final advice = <FaceAdvice>{};
      f.addListener(() => advice.add(f.advice));
      await f.start();
      await f.enroll();
      expect(advice, contains(FaceAdvice.holdStill));
    });

    test('a turn that is never seen is skipped, front is enough', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], obedient: false);
      final f = flow(cam);
      final skipped = <FacePose>[];
      await f.start();
      final samples = await f.enroll(onSkip: skipped.add);
      expect(samples, hasLength(6));
      expect(samples!.map((s) => s.$1), everyElement(FacePose.front));
      expect(skipped.toSet(), {FacePose.left, FacePose.right});
      expect(f.phase, FacePhase.done);
    });

    test('no steady frontal face: the enrollment fails', () async {
      final cam = FakeFaceCamera(
        embeddings: [unitVector(0)],
        box: const FaceBox(left: 0, top: 0, width: 60, height: 70),
      );
      final f = flow(cam);
      await f.start();
      expect(await f.enroll(), isNull);
      expect(f.phase, FacePhase.failed);
    });

    test('the controller reports what the camera sees', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)]);
      final f = flow(cam);
      await f.start();
      await f.enroll();
      expect(f.lastFaces, 1);
      expect(f.lastYaw, isNotNull);
    });

    test('a detector that sees nothing says so instead of waiting', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], blind: true);
      final f = flow(cam);
      final hints = <FaceHint>{};
      f.addListener(() => hints.add(f.hint));
      await f.start();
      expect(await f.enroll(), isNull);
      expect(hints, contains(FaceHint.noFace));
      expect(f.lastFaces, isNull);
    });

    test('a detector that throws fails the enrollment cleanly', () async {
      final cam = FakeFaceCamera(
        embeddings: [unitVector(0)],
        detectorThrows: true,
      );
      final f = flow(cam);
      await f.start();
      expect(await f.enroll(), isNull);
      expect(f.phase, FacePhase.failed);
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

    test('one capture that reads low does not stop a real person', () async {
      // MiniFASNet swings from frame to frame (light, blur, distance).
      final cam = FakeFaceCamera(
        embeddings: [unitVector(0)],
        realScores: [0.3, 0.99],
      );
      final f = flow(cam);
      await f.start();
      expect(await f.enroll(), isNotNull);
      expect(f.spoofSuspected, isFalse);
    });

    test('a real face reading a bit under 0.7 still enrolls', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], realScore: 0.6);
      final f = flow(cam);
      await f.start();
      expect(await f.enroll(), isNotNull);
    });

    test('the last real-face score is kept for the error readout', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], realScore: 0.2);
      final f = flow(cam);
      await f.start();
      await f.enroll();
      expect(f.lastRealScore, closeTo(0.2, 1e-9));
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

    test('a face whose nose sits low still counts as looking straight', () async {
      final cam = FakeFaceCamera(embeddings: [unitVector(0)], restPitch: -14);
      final f = flow(cam);
      await f.start();
      final r = await f.verify(policy: policy, templates: [unitVector(0)]);
      expect(r!.verified, isTrue);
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
