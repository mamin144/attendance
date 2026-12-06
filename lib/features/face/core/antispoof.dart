import 'dart:math' as math;
import 'dart:typed_data';

/// Face bounding box in pixels of the upright frame.
class FaceBox {
  final double left;
  final double top;
  final double width;
  final double height;
  const FaceBox({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  /// Smallest box holding every point (web: the face mesh landmarks).
  factory FaceBox.around(Iterable<(double, double)> points) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final (x, y) in points) {
      minX = math.min(minX, x);
      minY = math.min(minY, y);
      maxX = math.max(maxX, x);
      maxY = math.max(maxY, y);
    }
    return FaceBox(
      left: minX,
      top: minY,
      width: maxX - minX,
      height: maxY - minY,
    );
  }
}

/// MiniFASNet (minivision Silent-Face-Anti-Spoofing, Apache-2.0): two
/// small models that tell a live face from a photo, a screen replay or a
/// mask. Each looks at the face box grown by its own scale.
const antiSpoofSize = 80;
const antiSpoofScaleV2 = 2.7;
const antiSpoofScaleV1se = 4.0;

/// A capture passes when the averaged "real" probability reaches this.
/// Upstream calls a face real when "real" is the likeliest of the three
/// classes; 0.5 of the two-model mean keeps that while leaving room for
/// phone cameras (0.7 turned real faces away).
const antiSpoofMinReal = 0.5;

/// Captures that may read low before a sample counts as a photo or
/// screen: one frame swings with light, blur and distance.
const antiSpoofTries = 3;

/// Model input for one MiniFASNet: the box grown by [scale] around its
/// centre (shrunk to stay inside the frame), resized to 80x80 with
/// bilinear sampling, planar BGR, raw 0..255 (the upstream models take
/// unnormalized OpenCV BGR).
Float32List antiSpoofInput({
  required Uint8List rgb,
  required int width,
  required int height,
  required FaceBox box,
  required double scale,
}) {
  if (box.width <= 0 || box.height <= 0) {
    throw ArgumentError('face box must have a size');
  }
  final s = math.min(
    math.min((height - 1) / box.height, (width - 1) / box.width),
    scale,
  );
  final cx = box.left + box.width / 2;
  final cy = box.top + box.height / 2;
  final nw = box.width * s;
  final nh = box.height * s;
  final x1 = math.max(0, (cx - nw / 2).toInt());
  final y1 = math.max(0, (cy - nh / 2).toInt());
  final x2 = math.min(width - 1, (cx + nw / 2).toInt());
  final y2 = math.min(height - 1, (cy + nh / 2).toInt());
  if (x2 < x1 || y2 < y1) throw ArgumentError('face box is outside the frame');
  final cw = x2 - x1 + 1;
  final ch = y2 - y1 + 1;

  const n = antiSpoofSize;
  const plane = n * n;
  final out = Float32List(3 * plane);
  final fx = cw / n;
  final fy = ch / n;
  for (var j = 0; j < n; j++) {
    final sy = ((j + 0.5) * fy - 0.5).clamp(0.0, ch - 1.0);
    final y0 = sy.floor();
    final y1b = math.min(y0 + 1, ch - 1);
    final wy = sy - y0;
    for (var i = 0; i < n; i++) {
      final sx = ((i + 0.5) * fx - 0.5).clamp(0.0, cw - 1.0);
      final x0 = sx.floor();
      final x1b = math.min(x0 + 1, cw - 1);
      final wx = sx - x0;
      final a = ((y1 + y0) * width + x1 + x0) * 3;
      final b = ((y1 + y0) * width + x1 + x1b) * 3;
      final c = ((y1 + y1b) * width + x1 + x0) * 3;
      final d = ((y1 + y1b) * width + x1 + x1b) * 3;
      final o = j * n + i;
      for (var k = 0; k < 3; k++) {
        final top = rgb[a + k] * (1 - wx) + rgb[b + k] * wx;
        final bot = rgb[c + k] * (1 - wx) + rgb[d + k] * wx;
        // RGB channel k goes to BGR plane 2-k.
        out[(2 - k) * plane + o] = top * (1 - wy) + bot * wy;
      }
    }
  }
  return out;
}

/// Softmax probability of class 1 ("real") from the 3 model logits.
double realProbability(List<double> logits) {
  if (logits.length != 3 || logits.any((x) => !x.isFinite)) return 0;
  final m = logits.reduce(math.max);
  final e = [for (final x in logits) math.exp(x - m)];
  return e[1] / (e[0] + e[1] + e[2]);
}

/// Mean "real" probability over the models (upstream sums the softmax
/// of both MiniFASNets).
double combinedRealScore(List<List<double>> perModel) {
  if (perModel.isEmpty) return 0;
  var sum = 0.0;
  for (final l in perModel) {
    sum += realProbability(l);
  }
  return sum / perModel.length;
}
