import 'package:flutter/widgets.dart';

import '../core/face_math.dart';
import '../core/liveness.dart';
import 'face_camera_stub.dart'
    if (dart.library.js_interop) 'web_face_camera.dart'
    if (dart.library.io) 'android_face_camera.dart'
    as impl;

/// One detector pass: the liveness frame plus the five ordered
/// landmarks (null when there is not exactly one face).
class FaceObservation {
  final FaceFrame frame;
  final List<FacePoint>? points;
  const FaceObservation(this.frame, this.points);
}

/// Front camera + face detector + SFace, per platform.
abstract class FaceCamera {
  /// Loads the models and opens the front camera.
  Future<void> start();

  /// Live preview, mirrored like a selfie.
  Widget preview();

  /// Latest detection, or null while the camera warms up.
  FaceObservation? observe();

  /// Embeds the face at [points] in the current frame.
  Future<List<double>> embedCurrent(List<FacePoint> points);

  Future<void> stop();
}

FaceCamera createFaceCamera() => impl.createFaceCamera();
