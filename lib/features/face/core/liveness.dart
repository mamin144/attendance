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

  /// A blink is judged against the person's own open eyes (narrow eyes
  /// and detectors differ): both eyes must drop below [closedShare] of
  /// that level, then come back above [reopenShare] of it. Loose on
  /// purpose: a phone at a few frames a second rarely catches the eyes
  /// fully shut.
  static const closedShare = 0.7;
  static const reopenShare = 0.85;
  static const minOpen = 0.2;

  /// A turn is measured from where the head was when the challenge
  /// started (a phone held a little to the side reads "straight" as
  /// several degrees), to either side: left and right are easy to mix up
  /// on a mirrored preview, and a photo cannot turn either way.
  static const turnDegrees = 15.0;
  static const centerDegrees = 8.0;

  final LivenessKind kind;
  final int startedAtMs;
  LivenessState _state = LivenessState.waiting;
  int _step = 0;
  double _openRef = 0;
  double _baseYaw = 0;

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
      case LivenessKind.turnRight:
        _turn(f.yawDegrees);
    }
    return _state;
  }

  // open -> both closed -> open, against this person's open level
  void _blink(FaceFrame f) {
    final l = f.leftEyeOpen, r = f.rightEyeOpen;
    final avg = (l + r) / 2;
    if (_step == 0) {
      if (l > minOpen && r > minOpen) {
        _openRef = avg;
        _step = 1;
      }
    } else if (_step == 1) {
      final limit = _openRef * closedShare;
      if (l < limit && r < limit) {
        _step = 2;
      } else if (avg > _openRef) {
        _openRef = avg;
      }
    } else if (_step == 2) {
      final back = _openRef * reopenShare;
      if (l > back && r > back) _state = LivenessState.passed;
    }
  }

  // start -> turned either way -> back near the start
  void _turn(double yaw) {
    if (_step == 0) {
      _baseYaw = yaw;
      _step = 1;
    } else if (_step == 1 && (yaw - _baseYaw).abs() > turnDegrees) {
      _step = 2;
    } else if (_step == 2 && (yaw - _baseYaw).abs() < centerDegrees) {
      _state = LivenessState.passed;
    }
  }
}
