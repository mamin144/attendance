import 'package:attendance/features/face/camera/face_camera.dart';
import 'package:attendance/features/face/core/antispoof.dart';
import 'package:attendance/features/face/core/face_math.dart';
import 'package:attendance/features/face/core/liveness.dart';
import 'package:flutter/widgets.dart';

const _pts = [
  FacePoint(40, 50),
  FacePoint(70, 50),
  FacePoint(55, 65),
  FacePoint(42, 80),
  FacePoint(68, 80),
];

FaceObservation faceObs(int t, {double eyes = 1, int faces = 1, double yaw = 0}) =>
    FaceObservation(
      FaceFrame(
        faceCount: faces,
        leftEyeOpen: eyes,
        rightEyeOpen: eyes,
        yawDegrees: yaw,
        atMs: t,
      ),
      faces == 1 ? _pts : null,
      faces == 1
          ? const FaceBox(left: 30, top: 35, width: 50, height: 60)
          : null,
    );

/// Plays a blink on every liveness challenge (open, closed, open), and
/// hands out scripted embeddings with a scripted "real face" score.
class FakeFaceCamera implements FaceCamera {
  FakeFaceCamera({
    this.embeddings = const [],
    this.twoFaces = false,
    this.realScore = 0.99,
  });
  final List<List<double>> embeddings;
  final bool twoFaces;
  final double realScore;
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
    if (twoFaces) return faceObs(_t, faces: 2);
    final phase = _i++ % 3;
    return faceObs(_t, eyes: phase == 1 ? 0.05 : 0.95);
  }

  @override
  Future<FaceCapture> captureCurrent(FaceObservation obs) async =>
      FaceCapture(
        embedding: embeddings[embedCalls++ % embeddings.length],
        realScore: realScore,
      );

  @override
  Future<void> stop() async => stopped = true;
}


List<double> unitVector(int hot) =>
    List.generate(128, (i) => i == hot ? 1.0 : 0.0);
