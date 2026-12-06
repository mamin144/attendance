import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../camera/face_camera.dart';
import '../core/antispoof.dart';
import '../core/face_check_result.dart';
import '../core/face_policy.dart';
import '../core/face_pose.dart';
import '../core/face_verifier.dart';
import '../core/liveness.dart';

/// What to tell a person who is turning their head at enrollment.
enum FaceAdvice { none, turnMore, turnLess, otherWay, holdStill }

/// Where a face session is, for the screen to show.
enum FacePhase { starting, ready, liveness, posing, capturing, retry, done, failed }

/// Drives one enrollment or one verification on a [FaceCamera]. No
/// image is kept, only embeddings.
///
/// Enrollment walks the person through head poses (front first, then
/// left/right/up/down in a random order) and samples each pose only
/// when exactly one face is centred, at a good distance, eyes open,
/// steady, and not a photo or screen.
///
/// Verification asks for two different live movements, then compares a
/// steady frontal face with every enrolled template.
class FaceFlowController extends ChangeNotifier {
  FaceFlowController({
    required FaceCamera camera,
    math.Random? rng,
    this.tick = const Duration(milliseconds: 66),
    this.sampleGap = const Duration(milliseconds: 250),
    this.poseTimeout = const Duration(seconds: 20),
    this.captureTimeout = const Duration(seconds: 6),
    this.steadyFrames = 4,
  }) : _camera = camera,
       _rng = rng ?? math.Random();

  final FaceCamera _camera;
  final math.Random _rng;
  final Duration tick;
  final Duration sampleGap;
  final Duration poseTimeout;
  final Duration captureTimeout;
  final int steadyFrames;

  /// Wall-clock guard on top of the challenge's own 5 s frame clock, for
  /// a camera that stops delivering frames.
  static const _livenessWall = Duration(seconds: 11);

  /// Live movements asked for on each verification attempt.
  static const movementsPerAttempt = 2;
  static const defaultPerPose = 3;

  FacePhase phase = FacePhase.starting;
  LivenessKind? challengeKind;

  /// 1-based index of the current movement within the attempt.
  int challengeNumber = 0;
  FacePose? targetPose;
  FaceHint hint = FaceHint.ok;
  FaceAdvice advice = FaceAdvice.none;

  /// Enrollment's first turn: either side counts (left/right is easy to
  /// mix up on a mirrored preview). Cleared, and [targetPose] set to the
  /// side seen, as soon as a turn is caught.
  bool anySide = false;

  /// 1 for the first turn, 2 for "now the other side".
  int sideStage = 0;
  int attempt = 0;
  int samplesTaken = 0;
  int samplesTotal = 0;
  String? error;

  /// Set when a capture looked like a photo, a screen or a mask.
  bool spoofSuspected = false;

  /// The last "real face" score a capture got (0..1), for the readout.
  double? lastRealScore;
  bool _closed = false;
  double _pitchBaseline = 0.5;

  /// Pitch is only judged once this person's own frontal face is known:
  /// where the nose tip sits between eyes and mouth differs from face to
  /// face (and between detectors), so a fixed 0.5 would read many people
  /// as looking up or down.
  bool _hasBaseline = false;

  FaceCamera get camera => _camera;

  /// Share of the enrollment done, 0..1, for the progress ring.
  double get progress => samplesTotal == 0 ? 0 : samplesTaken / samplesTotal;

  void _set(FacePhase p) {
    phase = p;
    _notify();
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  void _advise(FaceAdvice a) {
    if (a == advice) return;
    advice = a;
    _notify();
  }

  void _hint(FaceHint h) {
    if (h == hint) return;
    hint = h;
    _notify();
  }

  Future<void> start() async {
    try {
      await _camera.start();
      _set(FacePhase.ready);
    } catch (e) {
      error = '$e';
      _set(FacePhase.failed);
      rethrow;
    }
  }

  Future<void> _wait() => Future<void>.delayed(tick);

  int _blindFrames = 0;

  /// One detector pass. A detector error counts as "nothing seen", and a
  /// run of empty passes is shown as "no face" so the person is never
  /// left without a hint.
  FaceObservation? _observe() {
    FaceObservation? o;
    try {
      o = _camera.observe();
    } catch (e) {
      error = '$e';
    }
    if (o == null) {
      if (++_blindFrames >= 5) {
        lastFaces = lastYaw = lastPitch = null;
        _hint(FaceHint.noFace);
      }
    } else {
      _blindFrames = 0;
    }
    return o;
  }

  /// [count] different random movements in a row. True when every one
  /// was performed live.
  Future<bool> passLiveness({int count = movementsPerAttempt}) async {
    final kinds = [...LivenessKind.values]..shuffle(_rng);
    for (var i = 0; i < count; i++) {
      challengeNumber = i + 1;
      if (!await _oneChallenge(kinds[i % kinds.length])) return false;
    }
    return true;
  }

  Future<bool> _oneChallenge(LivenessKind kind) async {
    challengeKind = kind;
    _set(FacePhase.liveness);
    final wall = Stopwatch()..start();
    LivenessChallenge? c;
    while (!_closed && wall.elapsed < _livenessWall) {
      final o = _observe();
      if (o != null) {
        c ??= LivenessChallenge(kind, startedAtMs: o.frame.atMs);
        final s = c.add(o.frame);
        if (s != LivenessState.waiting) return s == LivenessState.passed;
      }
      await _wait();
    }
    return false;
  }

  /// How [o] stands for a sample of [pose]: a hint to show, and whether
  /// the face is ready to be sampled (good frame AND pose reached).
  (FaceHint, bool) _judge(FaceObservation o, FacePose pose) {
    final f = o.frame;
    if (f.faceCount == 0) return (FaceHint.noFace, false);
    if (f.faceCount > 1) return (FaceHint.manyFaces, false);
    final box = o.box, points = o.points;
    if (box == null || points == null) return (FaceHint.noFace, false);
    final w = o.imageWidth, h = o.imageHeight;
    if (w != null && h != null) {
      final fh = frameHint(box: box, imageWidth: w, imageHeight: h);
      if (fh != FaceHint.ok) return (fh, false);
    }
    // Eyes are only judged facing the camera: a turned head hides one.
    if (pose == FacePose.front &&
        f.leftEyeOpen < 0.4 &&
        f.rightEyeOpen < 0.4) {
      return (FaceHint.eyesClosed, false);
    }
    final pitch = _hasBaseline
        ? pitchDegrees(pitchRatio(points), baseline: _pitchBaseline)
        : 0.0;
    final yaw = f.yawDegrees;
    if (pose != FacePose.left && pose != FacePose.right) {
      return (FaceHint.ok, pose.matches(yaw: yaw, pitch: pitch));
    }
    final ok = anySide
        ? FacePose.left.matches(yaw: yaw, pitch: pitch) ||
              FacePose.right.matches(yaw: yaw, pitch: pitch)
        : pose.matches(yaw: yaw, pitch: pitch);
    final wantSign = pose == FacePose.left ? 1 : -1;
    _advise(
      ok
          ? FaceAdvice.holdStill
          : yaw.abs() > 40
          ? FaceAdvice.turnLess
          : !anySide && yaw * wantSign <= -FacePose.turnDegrees
          ? FaceAdvice.otherWay
          : FaceAdvice.turnMore,
    );
    return (FaceHint.ok, ok);
  }

  /// Waits for a steady, well-framed face in [pose], then embeds it.
  /// Null on timeout, on a second face, or when it looks like a photo or
  /// screen (then [spoofSuspected] is set).
  Future<List<double>?> _sample(FacePose pose, Duration timeout) async {
    final steady = SteadyTracker(frames: steadyFrames);
    final wall = Stopwatch()..start();
    var lowReads = 0;
    while (!_closed && wall.elapsed < timeout) {
      final o = _observe();
      if (o != null) {
        _seen(o);
        final (h, ready) = _judge(o, pose);
        _hint(h);
        if (h == FaceHint.manyFaces) return null;
        if (!ready) {
          steady.reset();
        } else {
          final b = o.box!;
          final w = o.imageWidth ?? 1, hh = o.imageHeight ?? 1;
          final isSteady = steady.add(
            (b.left + b.width / 2) / w,
            (b.top + b.height / 2) / hh,
          );
          if (isSteady) {
            if (anySide) {
              // The side this person chose becomes the side to sample.
              anySide = false;
              targetPose =
                  o.frame.yawDegrees > 0 ? FacePose.left : FacePose.right;
              _notify();
            }
            final c = await _camera.captureCurrent(o);
            lastRealScore = c.realScore;
            if (c.realScore < antiSpoofMinReal) {
              if (++lowReads < antiSpoofTries) {
                // One frame can read low on a real face: look again.
                steady.reset();
                await _wait();
                continue;
              }
              spoofSuspected = true;
              _notify();
              return null;
            }
            if (pose == FacePose.front) _frontRatios.add(pitchRatio(o.points!));
            return c.embedding;
          }
        }
      }
      await _wait();
    }
    return null;
  }

  final _frontRatios = <double>[];

  /// What the camera saw last, for an on-screen readout while testing.
  int? lastFaces;
  double? lastYaw;
  double? lastPitch;

  void _seen(FaceObservation o) {
    lastFaces = o.frame.faceCount;
    final p = o.points;
    lastYaw = p == null ? null : o.frame.yawDegrees;
    lastPitch = p == null
        ? null
        : pitchDegrees(pitchRatio(p), baseline: _pitchBaseline);
  }

  /// Samples per head pose at enrollment: a steady frontal set, then a
  /// slight turn each way. Up/down are left out: the 2-D pitch estimate
  /// is too unreliable to guide people by.
  static const defaultPlan = {
    FacePose.front: 6,
    FacePose.left: 3,
    FacePose.right: 3,
  };

  /// Guided enrollment, front first, then the other poses of [plan] in a
  /// random order. A turn that is not seen in time is skipped (reported
  /// to [onSkip]); the frontal samples are required. Null when they
  /// cannot be taken, or on a second face, photo or screen.
  Future<List<(FacePose, List<double>)>?> enroll({
    Map<FacePose, int> plan = defaultPlan,
    void Function(FacePose pose)? onSkip,
  }) async {
    final rest = [...plan.keys]..remove(FacePose.front);
    final order = [if (plan.containsKey(FacePose.front)) FacePose.front, ...rest];
    final bothSides =
        plan.containsKey(FacePose.left) && plan.containsKey(FacePose.right);
    FacePose? firstSide;
    sideStage = 0;
    samplesTotal = plan.values.fold(0, (a, b) => a + b);
    samplesTaken = 0;
    spoofSuspected = false;
    _frontRatios.clear();
    _pitchBaseline = 0.5;
    _hasBaseline = false;
    final out = <(FacePose, List<double>)>[];
    for (final nominal in order) {
      var pose = nominal;
      final side = pose == FacePose.left || pose == FacePose.right;
      if (side && bothSides) {
        sideStage++;
        if (firstSide == null) {
          // First turn: whichever side the person goes to.
          anySide = true;
          targetPose = null;
        } else {
          pose = firstSide == FacePose.left ? FacePose.right : FacePose.left;
          targetPose = pose;
        }
      } else {
        targetPose = pose;
      }
      _advise(FaceAdvice.none);
      _set(FacePhase.posing);
      final want = plan[nominal]!;
      for (var i = 0; i < want; i++) {
        if (i > 0) await Future<void>.delayed(sampleGap);
        final e = await _sample(targetPose ?? FacePose.left, poseTimeout);
        if (side && bothSides && firstSide == null && !anySide) {
          firstSide = targetPose;
          pose = targetPose!;
        }
        if (e == null) {
          final optional = pose != FacePose.front &&
              !spoofSuspected &&
              hint != FaceHint.manyFaces &&
              !_closed;
          if (!optional) {
            _set(FacePhase.failed);
            return null;
          }
          // Not seen in time: count it as done so the ring still fills,
          // and move on.
          anySide = false;
          onSkip?.call(nominal);
          samplesTotal -= want - i;
          _notify();
          break;
        }
        out.add((pose, e));
        samplesTaken = out.length;
        _notify();
      }
      if (pose == FacePose.front && _frontRatios.isNotEmpty) {
        // Up/down are judged against this person's own frontal face.
        _pitchBaseline =
            _frontRatios.reduce((a, b) => a + b) / _frontRatios.length;
        _hasBaseline = true;
      }
    }
    targetPose = null;
    anySide = false;
    _advise(FaceAdvice.none);
    _set(FacePhase.done);
    return out;
  }

  /// Up to [FacePolicy.maxAttempts] tries of two live movements + match.
  /// Returns the result to store with the punch, or null when the
  /// company blocks the punch after the last failure.
  Future<FaceCheckResult?> verify({
    required FacePolicy policy,
    required List<List<double>> templates,
  }) async {
    final verifier = FaceVerifier(policy: policy, templates: templates);
    _hasBaseline = false;
    double? best;
    for (attempt = 1; attempt <= FacePolicy.maxAttempts; attempt++) {
      if (attempt > 1) _set(FacePhase.retry);
      if (!await passLiveness()) continue;
      targetPose = FacePose.front;
      _set(FacePhase.capturing);
      final e = await _sample(FacePose.front, captureTimeout);
      targetPose = null;
      if (e == null) continue;
      final step = verifier.attempt(e);
      if (best == null || step.score > best) best = step.score;
      if (step.result != null) {
        _set(
          step.outcome == FaceOutcome.verified
              ? FacePhase.done
              : FacePhase.failed,
        );
        return step.outcome == FaceOutcome.blocked ? null : step.result;
      }
    }
    // Some attempts never reached a score (liveness or detection failed).
    _set(FacePhase.failed);
    if (policy.failMode == FaceFailMode.block) return null;
    return best == null
        ? FaceCheckResult.notMatched
        : FaceCheckResult.fromOutcome(FaceOutcome.review, best);
  }

  Future<void> close() async {
    _closed = true;
    await _camera.stop();
  }
}
