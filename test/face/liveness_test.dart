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

  test('a turn to either side counts (left/right is easy to mix up '
      'on a mirrored preview)', () {
    final c = LivenessChallenge(LivenessKind.turnLeft, startedAtMs: 0);
    c.add(f(yaw: 0, t: 100));
    c.add(f(yaw: -30, t: 200));
    expect(c.add(f(yaw: 0, t: 300)), LivenessState.passed);
  });

  test('a turn is measured from where the head started, not from 0', () {
    // Phone held a little to the side: "straight" reads as 11 degrees.
    final c = LivenessChallenge(LivenessKind.turnRight, startedAtMs: 0);
    c.add(f(yaw: 11, t: 100));
    c.add(f(yaw: -6, t: 200));
    expect(c.add(f(yaw: 12, t: 300)), LivenessState.passed);
  });

  test('a small wobble is not a turn', () {
    final c = LivenessChallenge(LivenessKind.turnRight, startedAtMs: 0);
    c.add(f(yaw: 2, t: 100));
    c.add(f(yaw: -8, t: 200));
    expect(c.add(f(yaw: 1, t: 300)), LivenessState.waiting);
  });

  test('a blink is judged against the person own open eyes', () {
    // Narrow eyes read 0.55 open; a blink drops them to 0.3.
    final c = LivenessChallenge(LivenessKind.blink, startedAtMs: 0);
    c.add(f(l: 0.55, r: 0.55, t: 100));
    c.add(f(l: 0.56, r: 0.54, t: 200));
    c.add(f(l: 0.3, r: 0.32, t: 300));
    expect(c.add(f(l: 0.52, r: 0.55, t: 400)), LivenessState.passed);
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
