import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../camera/face_camera.dart';
import '../core/antispoof.dart';
import '../core/face_check_result.dart';
import '../core/face_policy.dart';
import '../core/face_verifier.dart';
import '../core/liveness.dart';

/// Where a face session is, for the screen to show.
enum FacePhase { starting, ready, liveness, capturing, retry, done, failed }

/// Drives one enrollment or one verification on a [FaceCamera]:
/// a random live challenge first, then embeddings. No image is kept.
class FaceFlowController extends ChangeNotifier {
  FaceFlowController({
    required FaceCamera camera,
    LivenessKind Function(math.Random rng)? challenge,
    math.Random? rng,
    this.tick = const Duration(milliseconds: 66),
    this.sampleGap = const Duration(milliseconds: 400),
  }) : _camera = camera,
       _pickChallenge = challenge ?? LivenessKind.random,
       _rng = rng ?? math.Random();

  final FaceCamera _camera;
  final LivenessKind Function(math.Random) _pickChallenge;
  final math.Random _rng;
  final Duration tick;
  final Duration sampleGap;

  /// Wall-clock guard on top of the challenge's own 5 s frame clock, for
  /// a camera that stops delivering frames.
  static const _livenessWall = Duration(seconds: 8);
  static const _captureWall = Duration(seconds: 4);

  FacePhase phase = FacePhase.starting;
  LivenessKind? challengeKind;
  int attempt = 0;
  int samplesTaken = 0;
  String? error;

  /// Set when a capture looked like a photo, a screen or a mask.
  bool spoofSuspected = false;
  bool _closed = false;

  FaceCamera get camera => _camera;

  void _set(FacePhase p) {
    phase = p;
    if (!_closed) notifyListeners();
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

  /// One random challenge. True when the person performed it live.
  Future<bool> passLiveness() async {
    challengeKind = _pickChallenge(_rng);
    _set(FacePhase.liveness);
    final wall = Stopwatch()..start();
    LivenessChallenge? c;
    while (!_closed && wall.elapsed < _livenessWall) {
      final o = _camera.observe();
      if (o != null) {
        c ??= LivenessChallenge(challengeKind!, startedAtMs: o.frame.atMs);
        final s = c.add(o.frame);
        if (s != LivenessState.waiting) return s == LivenessState.passed;
      }
      await _wait();
    }
    return false;
  }

  /// Embedding of the single live face now in frame, or null when there
  /// is not exactly one face in time or the face looks like a photo,
  /// screen or mask (then [spoofSuspected] is set).
  Future<List<double>?> captureEmbedding() async {
    _set(FacePhase.capturing);
    final wall = Stopwatch()..start();
    while (!_closed && wall.elapsed < _captureWall) {
      final o = _camera.observe();
      if (o != null && o.points != null && o.box != null) {
        final c = await _camera.captureCurrent(o);
        if (c.realScore < antiSpoofMinReal) {
          spoofSuspected = true;
          notifyListeners();
          return null;
        }
        return c.embedding;
      }
      await _wait();
    }
    return null;
  }

  /// Liveness, then [samples] embeddings a little apart. Null when the
  /// live check fails or a sample cannot be taken.
  Future<List<List<double>>?> enroll({int samples = 5}) async {
    if (!await passLiveness()) {
      _set(FacePhase.failed);
      return null;
    }
    final out = <List<double>>[];
    samplesTaken = 0;
    for (var i = 0; i < samples; i++) {
      if (i > 0) await Future<void>.delayed(sampleGap);
      final e = await captureEmbedding();
      if (e == null) {
        _set(FacePhase.failed);
        return null;
      }
      out.add(e);
      samplesTaken = out.length;
      notifyListeners();
    }
    _set(FacePhase.done);
    return out;
  }

  /// Up to [FacePolicy.maxAttempts] tries of liveness + match. Returns
  /// the result to store with the punch, or null when the company blocks
  /// the punch after the last failure.
  Future<FaceCheckResult?> verify({
    required FacePolicy policy,
    required List<List<double>> templates,
  }) async {
    final verifier = FaceVerifier(policy: policy, templates: templates);
    double? best;
    for (attempt = 1; attempt <= FacePolicy.maxAttempts; attempt++) {
      if (attempt > 1) _set(FacePhase.retry);
      if (!await passLiveness()) continue;
      final e = await captureEmbedding();
      if (e == null) continue;
      final step = verifier.attempt(e);
      if (best == null || step.score > best) best = step.score;
      if (step.result != null) {
        _set(step.outcome == FaceOutcome.verified
            ? FacePhase.done
            : FacePhase.failed);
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
