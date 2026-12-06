import 'dart:math' as math;

import 'package:attendance/features/face/camera/face_camera.dart';
import 'package:attendance/features/face/core/antispoof.dart';
import 'package:attendance/features/face/core/face_math.dart';
import 'package:attendance/features/face/core/face_pose.dart';
import 'package:attendance/features/face/core/liveness.dart';
import 'package:attendance/features/face/flow/face_flow_controller.dart';
import 'package:flutter/widgets.dart';

const fakeImageWidth = 480;
const fakeImageHeight = 640;

/// Five points whose nose height encodes [pitch] (degrees, + = up).
List<FacePoint> _points(double pitch) {
  final ratio = 0.5 - math.sin(pitch * math.pi / 180) / 2;
  return [
    const FacePoint(200, 300),
    const FacePoint(280, 300),
    FacePoint(240, 300 + ratio * 80),
    const FacePoint(205, 380),
    const FacePoint(275, 380),
  ];
}

/// A centred face of good size in a 480×640 frame.
const _box = FaceBox(left: 140, top: 200, width: 200, height: 240);

FaceObservation faceObs(
  int t, {
  double eyes = 1,
  int faces = 1,
  double yaw = 0,
  double pitch = 0,
  FaceBox box = _box,
}) => FaceObservation(
  FaceFrame(
    faceCount: faces,
    leftEyeOpen: eyes,
    rightEyeOpen: eyes,
    yawDegrees: yaw,
    atMs: t,
  ),
  faces == 1 ? _points(pitch) : null,
  faces == 1 ? box : null,
  fakeImageWidth,
  fakeImageHeight,
);

/// A person in front of the camera. When [obedient] (default) they do
/// what the controller asks: blink or turn for a challenge, hold the
/// requested head pose. Embeddings and the "real face" score are
/// scripted.
class FakeFaceCamera implements FaceCamera {
  FakeFaceCamera({
    this.embeddings = const [],
    this.twoFaces = false,
    this.realScore = 0.99,
    this.realScores,
    this.obedient = true,
    this.box = _box,
    this.startFailures = 0,
    this.blind = false,
    this.detectorThrows = false,
    this.restPitch = 0,
    this.turn = 25,
  });

  /// How far this person turns when asked to (degrees).
  final double turn;

  /// The pitch this person's frontal face reads as (faces differ: the
  /// nose tip does not sit half-way between eyes and mouth for everyone).
  final double restPitch;

  /// The detector never returns anything (models not ready, no frames).
  final bool blind;

  /// The detector throws on every frame.
  final bool detectorThrows;

  /// How many start() calls throw before one works (camera refused).
  int startFailures;
  final List<List<double>> embeddings;
  final bool twoFaces;
  final double realScore;

  /// Scripted per capture, in order (the last one repeats); overrides
  /// [realScore].
  final List<double>? realScores;
  int _captures = 0;
  final bool obedient;
  final FaceBox box;

  /// The controller to obey; set by [follow].
  FaceFlowController? _flow;
  int _t = 0;
  int _n = 0;
  int embedCalls = 0;
  bool started = false;
  bool stopped = false;
  final poses = <FacePose?>[];

  void follow(FaceFlowController f) => _flow = f;

  @override
  Future<void> start() async {
    if (startFailures > 0) {
      startFailures--;
      throw StateError('camera permission denied');
    }
    started = true;
  }

  @override
  Widget preview() => const SizedBox();

  @override
  FaceObservation? observe() {
    _t += 100;
    if (detectorThrows) throw StateError('detector failed');
    if (blind) return null;
    final beat = _n++ % 3 == 1; // open/centre, ACTION, open/centre
    if (twoFaces) return faceObs(_t, faces: 2);
    final f = _flow;
    if (!obedient || f == null) {
      return faceObs(_t, box: box, pitch: restPitch);
    }
    if (f.phase == FacePhase.liveness) {
      return switch (f.challengeKind) {
        LivenessKind.blink => faceObs(_t, eyes: beat ? 0.05 : 0.95, box: box),
        LivenessKind.turnLeft => faceObs(_t, yaw: beat ? 25 : 0, box: box),
        LivenessKind.turnRight => faceObs(_t, yaw: beat ? -25 : 0, box: box),
        null => faceObs(_t, box: box),
      };
    }
    if (f.phase == FacePhase.posing && f.anySide) {
      // "Either side": this person always picks their left.
      return faceObs(_t, yaw: turn, pitch: restPitch, box: box);
    }
    final (yaw, pitch) = switch (f.targetPose) {
      FacePose.left => (turn, 0.0),
      FacePose.right => (-turn, 0.0),
      FacePose.up => (0.0, 18.0),
      FacePose.down => (0.0, -18.0),
      FacePose.front || null => (0.0, 0.0),
    };
    return faceObs(_t, yaw: yaw, pitch: pitch + restPitch, box: box);
  }

  @override
  Future<FaceCapture> captureCurrent(FaceObservation obs) async {
    poses.add(_flow?.targetPose);
    return FaceCapture(
      embedding: embeddings[embedCalls++ % embeddings.length],
      realScore: realScores == null
          ? realScore
          : realScores![(_captures++).clamp(0, realScores!.length - 1)],
    );
  }

  @override
  Future<void> stop() async => stopped = true;
}

List<double> unitVector(int hot) =>
    List.generate(128, (i) => i == hot ? 1.0 : 0.0);
