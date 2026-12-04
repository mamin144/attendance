import 'package:flutter/widgets.dart';

import '../core/antispoof.dart';
import '../core/face_math.dart';
import '../core/liveness.dart';
import 'face_camera_stub.dart'
    if (dart.library.js_interop) 'web_face_camera.dart'
    if (dart.library.io) 'android_face_camera.dart'
    as impl;

/// One detector pass: the liveness frame plus the five ordered
/// landmarks and the face box (null when there is not exactly one face),
/// in an upright, unmirrored [imageWidth] × [imageHeight] frame.
class FaceObservation {
  final FaceFrame frame;
  final List<FacePoint>? points;
  final FaceBox? box;
  final int? imageWidth;
  final int? imageHeight;
  const FaceObservation(
    this.frame,
    this.points, [
    this.box,
    this.imageWidth,
    this.imageHeight,
  ]);
}

/// What one frame gave: the SFace embedding and how likely the face is
/// a live person rather than a photo, screen or mask (MiniFASNet, 0..1).
/// Both come from the same frame.
class FaceCapture {
  final List<double> embedding;
  final double realScore;
  const FaceCapture({required this.embedding, required this.realScore});
}

/// Front camera + face detector + SFace, per platform.
abstract class FaceCamera {
  /// Loads the models and opens the front camera.
  Future<void> start();

  /// Live preview, mirrored like a selfie.
  Widget preview();

  /// Latest detection, or null while the camera warms up.
  FaceObservation? observe();

  /// Embeds the face in [obs] and scores it for spoofing, on one frame.
  Future<FaceCapture> captureCurrent(FaceObservation obs);

  Future<void> stop();
}

FaceCamera createFaceCamera() => impl.createFaceCamera();

/// Prepares the face models ahead of the first face screen (web).
Future<void> warmUpFaceEngine() => impl.warmUpFaceEngine();
