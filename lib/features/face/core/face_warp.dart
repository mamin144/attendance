import 'dart:typed_data';

import 'face_math.dart';

const kAlignedSize = 112;

/// Crops and aligns a face: produces a 112x112 RGB image (interleaved
/// bytes) where [toAligned] maps source coordinates to aligned ones
/// (from [estimateSimilarity] with [kFaceTemplate112]). Bilinear
/// sampling; outside the source is black.
Uint8List warpTo112({
  required Uint8List rgb,
  required int width,
  required int height,
  required SimilarityTransform toAligned,
}) {
  if (rgb.length != width * height * 3) {
    throw ArgumentError('rgb must be width*height*3 bytes');
  }
  final inv = toAligned.inverse();
  final out = Uint8List(kAlignedSize * kAlignedSize * 3);
  for (var y = 0; y < kAlignedSize; y++) {
    for (var x = 0; x < kAlignedSize; x++) {
      final s = inv.apply(FacePoint(x.toDouble(), y.toDouble()));
      final o = (y * kAlignedSize + x) * 3;
      final x0 = s.x.floor(), y0 = s.y.floor();
      if (x0 < 0 || y0 < 0 || x0 >= width || y0 >= height) continue;
      final x1 = x0 + 1 < width ? x0 + 1 : x0;
      final y1 = y0 + 1 < height ? y0 + 1 : y0;
      final fx = s.x - x0, fy = s.y - y0;
      for (var c = 0; c < 3; c++) {
        final p00 = rgb[(y0 * width + x0) * 3 + c];
        final p10 = rgb[(y0 * width + x1) * 3 + c];
        final p01 = rgb[(y1 * width + x0) * 3 + c];
        final p11 = rgb[(y1 * width + x1) * 3 + c];
        final top = p00 + (p10 - p00) * fx;
        final bottom = p01 + (p11 - p01) * fx;
        out[o + c] = (top + (bottom - top) * fy).round().clamp(0, 255);
      }
    }
  }
  return out;
}

/// SFace input as OpenCV's FaceRecognizerSF builds it:
/// `blobFromImage(aligned, 1, Size(112,112), Scalar(0,0,0), swapRB=true)`
/// on a BGR Mat, i.e. NCHW float, planar RGB, raw 0..255.
Float32List toSFaceInput(Uint8List aligned) {
  const plane = kAlignedSize * kAlignedSize;
  if (aligned.length != plane * 3) {
    throw ArgumentError('expected a 112x112 RGB image');
  }
  final t = Float32List(plane * 3);
  for (var i = 0; i < plane; i++) {
    t[i] = aligned[i * 3].toDouble(); // R
    t[plane + i] = aligned[i * 3 + 1].toDouble(); // G
    t[2 * plane + i] = aligned[i * 3 + 2].toDouble(); // B
  }
  return t;
}
