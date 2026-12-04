import 'dart:math' as math;

import 'antispoof.dart';
import 'face_math.dart';

/// Where the nose tip sits between the eye line (0) and the mouth line
/// (1) on the five ordered points. About 0.5 on a frontal face; smaller
/// when the head tilts up. 0.5 when the points are degenerate.
double pitchRatio(List<FacePoint> p) {
  final eyeY = (p[0].y + p[1].y) / 2;
  final mouthY = (p[3].y + p[4].y) / 2;
  final span = mouthY - eyeY;
  if (span.abs() < 1e-6) return 0.5;
  return (p[2].y - eyeY) / span;
}

/// Rough head pitch in degrees from [ratio] against the person's own
/// frontal [baseline]; positive = head up. Same scale as the yaw
/// estimate (ratio change ≈ 0.5·sin(angle)).
double pitchDegrees(double ratio, {required double baseline}) {
  final r = ((baseline - ratio) * 2).clamp(-1.0, 1.0);
  return math.asin(r) * 180 / math.pi;
}

/// Head directions captured at enrollment.
enum FacePose {
  front,
  left,
  right,
  up,
  down;

  static const _turn = 12.0;

  /// How far a head turn must go to count as left/right.
  static const turnDegrees = _turn;
  static const _tilt = 12.0;
  static const _tooFar = 40.0;
  static const _still = 10.0;

  /// [yaw]: positive = the subject's own left. [pitch]: positive = up.
  bool matches({required double yaw, required double pitch}) {
    if (yaw.abs() > _tooFar || pitch.abs() > _tooFar) return false;
    return switch (this) {
      FacePose.front => yaw.abs() < _still && pitch.abs() < _still,
      FacePose.left => yaw >= _turn && pitch.abs() < _turn,
      FacePose.right => yaw <= -_turn && pitch.abs() < _turn,
      FacePose.up => pitch >= _tilt && yaw.abs() < _turn,
      FacePose.down => pitch <= -_tilt && yaw.abs() < _turn,
    };
  }
}

/// What the person should fix about how the face sits in the frame.
enum FaceHint { ok, noFace, manyFaces, tooFar, tooClose, offCenter, eyesClosed }

/// Face width as a share of the frame width, and how far the face
/// centre may sit from the frame centre (share of each side).
const minFaceShare = 0.28;
const maxFaceShare = 0.72;
const maxCenterOffset = 0.15;

/// Is the face in [box] centred and at a good distance in an upright,
/// [imageWidth] × [imageHeight] frame?
FaceHint frameHint({
  required FaceBox box,
  required int imageWidth,
  required int imageHeight,
}) {
  final share = box.width / imageWidth;
  final cx = (box.left + box.width / 2) / imageWidth;
  final cy = (box.top + box.height / 2) / imageHeight;
  if ((cx - 0.5).abs() > maxCenterOffset ||
      (cy - 0.5).abs() > maxCenterOffset) {
    return FaceHint.offCenter;
  }
  if (share < minFaceShare) return FaceHint.tooFar;
  if (share > maxFaceShare) return FaceHint.tooClose;
  return FaceHint.ok;
}

/// True once the face centre has stayed within [maxMove] (share of the
/// frame) for [frames] frames in a row: no blurry in-between shot.
class SteadyTracker {
  SteadyTracker({this.frames = 5, this.maxMove = 0.03});
  final int frames;
  final double maxMove;
  double? _x, _y;
  int _count = 0;

  bool add(double x, double y) {
    final px = _x, py = _y;
    if (px != null &&
        py != null &&
        (x - px).abs() <= maxMove &&
        (y - py).abs() <= maxMove) {
      _count++;
    } else {
      _count = 1;
    }
    _x = x;
    _y = y;
    return _count >= frames;
  }

  void reset() {
    _x = _y = null;
    _count = 0;
  }
}
