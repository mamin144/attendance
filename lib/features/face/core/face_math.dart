import 'dart:math' as math;

/// Pure math for on-device face verification: no camera, no model, so it
/// is fully unit-testable and identical on Android and web.

/// Cosine similarity in [-1, 1]. Throws on mismatched, empty or zero
/// vectors (a zero embedding means the model produced nothing useful).
double cosineSimilarity(List<double> a, List<double> b) {
  if (a.isEmpty || a.length != b.length) {
    throw ArgumentError('embeddings must be non-empty and the same length');
  }
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) throw ArgumentError('zero embedding');
  return dot / (math.sqrt(na) * math.sqrt(nb));
}

List<double> l2Normalize(List<double> v) {
  var n = 0.0;
  for (final x in v) {
    n += x * x;
  }
  if (n == 0) throw ArgumentError('zero vector');
  final inv = 1 / math.sqrt(n);
  return [for (final x in v) x * inv];
}

/// Enrollment template: mean of the normalized samples, normalized again.
List<double> averageEmbedding(List<List<double>> samples) {
  if (samples.isEmpty) throw ArgumentError('no samples');
  final len = samples.first.length;
  final sum = List<double>.filled(len, 0);
  for (final s in samples) {
    if (s.length != len) throw ArgumentError('samples differ in length');
    final n = l2Normalize(s);
    for (var i = 0; i < len; i++) {
      sum[i] += n[i];
    }
  }
  return l2Normalize(sum);
}

class FacePoint {
  final double x;
  final double y;
  const FacePoint(this.x, this.y);

  @override
  String toString() => 'FacePoint($x, $y)';
}

/// The standard 5-point template for 112x112 aligned faces (the one SFace
/// and ArcFace-style recognizers are trained on), in this order:
/// right eye, left eye (subject's), nose tip, mouth right, mouth left —
/// i.e. left-to-right as seen in the image.
const kFaceTemplate112 = <FacePoint>[
  FacePoint(38.2946, 51.6963),
  FacePoint(73.5318, 51.5014),
  FacePoint(56.0252, 71.7366),
  FacePoint(41.5493, 92.3655),
  FacePoint(70.7299, 92.2041),
];

/// 2D similarity transform: x' = a·x − b·y + tx, y' = b·x + a·y + ty.
class SimilarityTransform {
  final double a, b, tx, ty;
  const SimilarityTransform(this.a, this.b, this.tx, this.ty);

  FacePoint apply(FacePoint p) =>
      FacePoint(a * p.x - b * p.y + tx, b * p.x + a * p.y + ty);

  /// Inverse, for sampling: each output pixel reads its source pixel.
  SimilarityTransform inverse() {
    final d = a * a + b * b;
    final ia = a / d, ib = -b / d;
    return SimilarityTransform(
      ia,
      ib,
      -(ia * tx - ib * ty),
      -(ib * tx + ia * ty),
    );
  }
}

/// Least-squares similarity mapping the detected landmarks [src] onto
/// [dst] (normally [kFaceTemplate112]). Exactly five points each side.
SimilarityTransform estimateSimilarity(
  List<FacePoint> src,
  List<FacePoint> dst,
) {
  if (src.length != 5 || dst.length != 5) {
    throw ArgumentError('need exactly five landmarks');
  }
  double msx = 0, msy = 0, mdx = 0, mdy = 0;
  for (var i = 0; i < 5; i++) {
    msx += src[i].x;
    msy += src[i].y;
    mdx += dst[i].x;
    mdy += dst[i].y;
  }
  msx /= 5;
  msy /= 5;
  mdx /= 5;
  mdy /= 5;
  double num1 = 0, num2 = 0, den = 0;
  for (var i = 0; i < 5; i++) {
    final sx = src[i].x - msx, sy = src[i].y - msy;
    final dx = dst[i].x - mdx, dy = dst[i].y - mdy;
    num1 += sx * dx + sy * dy;
    num2 += sx * dy - sy * dx;
    den += sx * sx + sy * sy;
  }
  if (den == 0) throw ArgumentError('degenerate landmarks');
  final a = num1 / den, b = num2 / den;
  return SimilarityTransform(
    a,
    b,
    mdx - (a * msx - b * msy),
    mdy - (b * msx + a * msy),
  );
}
