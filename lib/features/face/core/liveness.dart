import 'dart:math' as math;

/// One camera frame as the detector saw it. Platform adapters (ML Kit on
/// Android, MediaPipe on web) fill this in.
class FaceFrame {
  final int faceCount;

  /// Eye-open probability 0..1 (subject's own left/right).
  final double leftEyeOpen;
  final double rightEyeOpen;

  /// Head yaw in degrees; positive = the subject turned to THEIR left.
  /// Adapters normalize their platform's sign and any mirroring.
  final double yawDegrees;
  final int atMs;

  const FaceFrame({
    required this.faceCount,
    required this.leftEyeOpen,
    required this.rightEyeOpen,
    required this.yawDegrees,
    required this.atMs,
  });
}

enum LivenessKind {
  blink,
  turnLeft,
  turnRight;

  static LivenessKind random(math.Random rng) =>
      values[rng.nextInt(values.length)];
}

enum LivenessState { waiting, passed, failed }

/// A random challenge the person must perform live within [timeoutMs].
/// A photo cannot blink or turn on request; a second face fails at once.
class LivenessChallenge {
  /// Long enough for someone who reads the instruction first.
  static const timeoutMs = 9000;

  /// Loose on purpose: phone cameras at a few frames a second rarely
  /// catch a blink fully shut (the web detector scores it ~0.5).
  static const openAbove = 0.6;
  static const closedBelow = 0.5;
  static const turnDegrees = 15.0;
  static const centerDegrees = 8.0;

  final LivenessKind kind;
  final int startedAtMs;
  LivenessState _state = LivenessState.waiting;
  int _step = 0;

  LivenessChallenge(this.kind, {required this.startedAtMs});

  LivenessState get state => _state;

  LivenessState add(FaceFrame f) {
    if (_state != LivenessState.waiting) return _state;
    if (f.atMs - startedAtMs > timeoutMs) {
      return _state = LivenessState.failed;
    }
    if (f.faceCount > 1) return _state = LivenessState.failed;
    if (f.faceCount == 0) return _state;
    switch (kind) {
      case LivenessKind.blink:
        _blink(f);
      case LivenessKind.turnLeft:
        _turn(f.yawDegrees);
      case LivenessKind.turnRight:
        _turn(-f.yawDegrees);
    }
    return _state;
  }

  // open -> both closed -> open
  void _blink(FaceFrame f) {
    final open = f.leftEyeOpen > openAbove && f.rightEyeOpen > openAbove;
    final closed = f.leftEyeOpen < closedBelow && f.rightEyeOpen < closedBelow;
    if (_step == 0 && open) {
      _step = 1;
    } else if (_step == 1 && closed) {
      _step = 2;
    } else if (_step == 2 && open) {
      _state = LivenessState.passed;
    }
  }

  // center -> turned the asked way -> center
  void _turn(double yaw) {
    if (_step == 0 && yaw.abs() < centerDegrees) {
      _step = 1;
    } else if (_step == 1 && yaw > turnDegrees) {
      _step = 2;
    } else if (_step == 2 && yaw.abs() < centerDegrees) {
      _state = LivenessState.passed;
    }
  }
}
