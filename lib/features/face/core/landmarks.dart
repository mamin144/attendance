import 'dart:math' as math;
import 'dart:typed_data';

import 'face_math.dart';

/// Orders detector landmarks like [kFaceTemplate112]: the two eyes and
/// the two mouth corners left-to-right as seen in the (unmirrored)
/// image, nose in the middle. Works for any upright face, so adapters do
/// not need to know which eye the detector calls "left".
List<FacePoint> fivePoints({
  required List<FacePoint> eyes,
  required FacePoint nose,
  required List<FacePoint> mouthCorners,
}) {
  if (eyes.length != 2 || mouthCorners.length != 2) {
    throw ArgumentError('two eyes and two mouth corners');
  }
  final e = [...eyes]..sort((a, b) => a.x.compareTo(b.x));
  final m = [...mouthCorners]..sort((a, b) => a.x.compareTo(b.x));
  return [e[0], e[1], nose, m[0], m[1]];
}

/// Rough head yaw from the five points of an UNMIRRORED front-camera
/// image: positive when the nose moves toward image-right, i.e. the
/// subject turned to their own left (the [FaceFrame] convention).
double estimateYawDegrees(List<FacePoint> p) {
  final eyeMidX = (p[0].x + p[1].x) / 2;
  final eyeDist = (p[1].x - p[0].x).abs();
  if (eyeDist == 0) return 0;
  final r = ((p[2].x - eyeMidX) / eyeDist).clamp(-1.0, 1.0);
  // r ≈ 0.5·sin(yaw) for a typical face; scale back to degrees.
  return math.asin((r * 2).clamp(-1.0, 1.0)) * 180 / math.pi;
}

Uint8List rgbaToRgb(Uint8List rgba) {
  if (rgba.length % 4 != 0) throw ArgumentError('not RGBA');
  final n = rgba.length ~/ 4;
  final out = Uint8List(n * 3);
  for (var i = 0; i < n; i++) {
    out[i * 3] = rgba[i * 4];
    out[i * 3 + 1] = rgba[i * 4 + 1];
    out[i * 3 + 2] = rgba[i * 4 + 2];
  }
  return out;
}
