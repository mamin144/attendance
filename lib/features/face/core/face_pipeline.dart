import 'dart:typed_data';

import 'antispoof.dart';
import 'face_math.dart';
import 'face_warp.dart';

/// Runs one ONNX model on its input tensor (platform specific: ONNX
/// Runtime on Android, onnxruntime-web in the browser). SFace takes
/// 1x3x112x112, MiniFASNet 1x3x80x80.
abstract class FaceModelRunner {
  Future<Float32List> run(Float32List input);
}

/// Same steps on every platform: align with the five landmarks, build
/// the model tensor, run, L2-normalize. Identical preprocessing is what
/// makes an Android enrollment match a web check-in.
Future<List<double>> embedFace({
  required Uint8List rgb,
  required int width,
  required int height,
  required List<FacePoint> points,
  required FaceModelRunner runner,
}) async {
  final t = estimateSimilarity(points, kFaceTemplate112);
  final aligned = warpTo112(
    rgb: rgb,
    width: width,
    height: height,
    toAligned: t,
  );
  final out = await runner.run(toSFaceInput(aligned));
  if (out.length != 128) {
    throw StateError('model returned ${out.length} values, expected 128');
  }
  return l2Normalize([for (final x in out) x.toDouble()]);
}

/// MiniFASNet V2 + V1SE on the face [box]; mean "real" probability.
Future<double> antiSpoofScore({
  required Uint8List rgb,
  required int width,
  required int height,
  required FaceBox box,
  required FaceModelRunner v2,
  required FaceModelRunner v1se,
}) async {
  Future<List<double>> logits(FaceModelRunner r, double scale) async {
    final out = await r.run(
      antiSpoofInput(
        rgb: rgb,
        width: width,
        height: height,
        box: box,
        scale: scale,
      ),
    );
    return [for (final x in out) x.toDouble()];
  }

  return combinedRealScore([
    await logits(v2, antiSpoofScaleV2),
    await logits(v1se, antiSpoofScaleV1se),
  ]);
}
