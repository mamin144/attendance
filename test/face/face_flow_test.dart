import 'dart:math' as math;

import 'package:attendance/features/face/camera/face_camera.dart';
import 'package:attendance/features/face/core/face_math.dart';
import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/core/liveness.dart';
import 'package:attendance/features/face/flow/face_flow_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _pts = [
  FacePoint(40, 50),
  FacePoint(70, 50),
  FacePoint(55, 65),
  FacePoint(42, 80),
  FacePoint(68, 80),
];

FaceObservation _obs(int t, {double eyes = 1, int faces = 1, double yaw = 0}) =>
    FaceObservation(
      FaceFrame(
        faceCount: faces,
        leftEyeOpen: eyes,
        rightEyeOpen: eyes,
        yawDegrees: yaw,
        atMs: t,
      ),
      faces == 1 ? _pts : null,
    );

/// Plays a blink on every liveness challenge (open, closed, open), and
/// hands out scripted embeddings.
class _FakeCamera implements FaceCamera {
  _FakeCamera({this.embeddings = const [], this.twoFaces = false});
  final List<List<double>> embeddings;
  final bool twoFaces;
  int _t = 0;
  int _i = 0;
  int embedCalls = 0;
  bool started = false;
  bool stopped = false;

  @override
  Future<void> start() async => started = true;

  @override
  Widget preview() => const SizedBox();

  @override
  FaceObservation? observe() {
    _t += 100;
    if (twoFaces) return _obs(_t, faces: 2);
    final phase = _i++ % 3;
    return _obs(_t, eyes: phase == 1 ? 0.05 : 0.95);
  }

  @override
  Future<List<double>> embedCurrent(List<FacePoint> points) async =>
      embeddings[embedCalls++ % embeddings.length];

  @override
  Future<void> stop() async => stopped = true;
}

List<double> _unit(int hot) => List.generate(128, (i) => i == hot ? 1.0 : 0.0);

void main() {
  FaceFlowController flow(_FakeCamera cam) => FaceFlowController(
    camera: cam,
    // Always a blink: the fake camera plays blinks.
    challenge: (_) => LivenessKind.blink,
    rng: math.Random(1),
    tick: Duration.zero,
    sampleGap: Duration.zero,
  );

  test('enroll: liveness then the requested number of samples', () async {
    final cam = _FakeCamera(embeddings: [_unit(0), _unit(0), _unit(0)]);
    final f = flow(cam);
    await f.start();
    final samples = await f.enroll(samples: 3);
    expect(samples, hasLength(3));
    expect(cam.started, isTrue);
    await f.close();
    expect(cam.stopped, isTrue);
  });

  test('verify: the same face matches on the first attempt', () async {
    final cam = _FakeCamera(embeddings: [_unit(0)]);
    final f = flow(cam);
    await f.start();
    final r = await f.verify(policy: const FacePolicy(required: true), template: _unit(0));
    expect(r!.verified, isTrue);
    expect(r.score, closeTo(1, 1e-9));
    expect(cam.embedCalls, 1);
  });

  test('verify: a different face is tried three times, then reviewed', () async {
    final cam = _FakeCamera(embeddings: [_unit(5)]);
    final f = flow(cam);
    await f.start();
    final r = await f.verify(policy: const FacePolicy(required: true), template: _unit(0));
    expect(cam.embedCalls, FacePolicy.maxAttempts);
    expect(r!.verified, isFalse);
    expect(r.needsReview, isTrue);
    expect(r.method, 'onDeviceFace');
  });

  test('verify in block mode: no punch after the last failure', () async {
    final cam = _FakeCamera(embeddings: [_unit(5)]);
    final f = flow(cam);
    await f.start();
    final r = await f.verify(
      policy: const FacePolicy(required: true, failMode: FaceFailMode.block),
      template: _unit(0),
    );
    expect(r, isNull);
  });

  test('a second face fails liveness and is never embedded', () async {
    final cam = _FakeCamera(embeddings: [_unit(0)], twoFaces: true);
    final f = flow(cam);
    await f.start();
    final r = await f.verify(policy: const FacePolicy(required: true), template: _unit(0));
    expect(cam.embedCalls, 0);
    expect(r!.verified, isFalse);
    expect(r.score, isNull);
    expect(r.needsReview, isTrue);
  });
}
