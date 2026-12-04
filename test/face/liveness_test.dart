import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/liveness.dart';

FaceFrame f({
  double l = 0.9,
  double r = 0.9,
  double yaw = 0,
  int faces = 1,
  int t = 0,
}) => FaceFrame(
  faceCount: faces,
  leftEyeOpen: l,
  rightEyeOpen: r,
  yawDegrees: yaw,
  atMs: t,
);

void main() {
  test('blink: open, closed, open passes', () {
    final c = LivenessChallenge(LivenessKind.blink, startedAtMs: 0);
    expect(c.add(f(t: 100)), LivenessState.waiting);
    expect(c.add(f(l: 0.1, r: 0.1, t: 200)), LivenessState.waiting);
    expect(c.add(f(t: 300)), LivenessState.passed);
  });

  test('a soft blink (eyes only partly shut on camera) counts', () {
    final c = LivenessChallenge(LivenessKind.blink, startedAtMs: 0);
    c.add(f(l: 0.65, r: 0.7, t: 100));
    c.add(f(l: 0.4, r: 0.45, t: 200));
    expect(c.add(f(l: 0.7, r: 0.7, t: 300)), LivenessState.passed);
  });

  test('a slow person still has time: a turn done after 7 s passes', () {
    final c = LivenessChallenge(LivenessKind.turnRight, startedAtMs: 0);
    c.add(f(yaw: 0, t: 100));
    c.add(f(yaw: -17, t: 6500));
    expect(c.add(f(yaw: -3, t: 7000)), LivenessState.passed);
  });

  test('blink without opening first does not count', () {
    final c = LivenessChallenge(LivenessKind.blink, startedAtMs: 0);
    expect(c.add(f(l: 0.1, r: 0.1, t: 100)), LivenessState.waiting);
    expect(c.add(f(t: 200)), LivenessState.waiting);
  });

  test('one eye closing is not a blink', () {
    final c = LivenessChallenge(LivenessKind.blink, startedAtMs: 0);
    c.add(f(t: 100));
    c.add(f(l: 0.1, r: 0.9, t: 200));
    expect(c.add(f(t: 300)), LivenessState.waiting);
  });

  test('turn left then back to center passes', () {
    final c = LivenessChallenge(LivenessKind.turnLeft, startedAtMs: 0);
    expect(c.add(f(yaw: 0, t: 100)), LivenessState.waiting);
    expect(c.add(f(yaw: 30, t: 200)), LivenessState.waiting);
    expect(c.add(f(yaw: 2, t: 300)), LivenessState.passed);
  });

  test('turning the wrong way does not pass', () {
    final c = LivenessChallenge(LivenessKind.turnLeft, startedAtMs: 0);
    c.add(f(yaw: 0, t: 100));
    c.add(f(yaw: -30, t: 200));
    expect(c.add(f(yaw: 0, t: 300)), LivenessState.waiting);
  });

  test('a second face fails the challenge', () {
    final c = LivenessChallenge(LivenessKind.blink, startedAtMs: 0);
    expect(c.add(f(faces: 2, t: 100)), LivenessState.failed);
    expect(c.add(f(t: 200)), LivenessState.failed);
  });

  test('frames with no face are ignored, timeout fails', () {
    final c = LivenessChallenge(LivenessKind.blink, startedAtMs: 0);
    expect(c.add(f(faces: 0, t: 100)), LivenessState.waiting);
    expect(c.add(f(t: LivenessChallenge.timeoutMs + 1)), LivenessState.failed);
  });

  test('random challenge covers every kind', () {
    final rng = math.Random(1);
    final kinds = {for (var i = 0; i < 50; i++) LivenessKind.random(rng)};
    expect(kinds, LivenessKind.values.toSet());
  });
}
