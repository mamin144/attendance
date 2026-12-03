import 'face_policy.dart';

/// The face result stored on a check-in/out (`<side>Verified`,
/// `<side>FaceMethod`, `<side>FaceScore`). The rules accept
/// `verified == true` only with method `onDeviceFace` and a score.
class FaceCheckResult {
  static const methodNone = 'none';
  static const methodOnDevice = 'onDeviceFace';

  final bool verified;
  final String method;
  final double? score;
  final bool needsReview;

  const FaceCheckResult._(
    this.verified,
    this.method,
    this.score,
    this.needsReview,
  );

  /// No face check ran (company has it off, or the platform cannot).
  static const none = FaceCheckResult._(false, methodNone, null, false);

  /// Rebuilds a result read back from local storage. A stored row can
  /// never claim more than the rules accept: verified needs the on-device
  /// method and a score in -1..1.
  factory FaceCheckResult.stored({
    required bool verified,
    required String? method,
    required double? score,
  }) {
    if (method != methodOnDevice) return none;
    final s = score != null && score.isFinite && score >= -1 && score <= 1
        ? score
        : null;
    return FaceCheckResult._(verified && s != null, methodOnDevice, s, false);
  }

  @override
  bool operator ==(Object other) =>
      other is FaceCheckResult &&
      other.verified == verified &&
      other.method == method &&
      other.score == score &&
      other.needsReview == needsReview;

  @override
  int get hashCode => Object.hash(verified, method, score, needsReview);

  /// Every attempt failed before a score existed (liveness failed or no
  /// single face): stored unverified, for the admin to review.
  static const notMatched = FaceCheckResult._(
    false,
    methodOnDevice,
    null,
    true,
  );

  factory FaceCheckResult.fromOutcome(FaceOutcome outcome, double score) =>
      FaceCheckResult._(
        outcome == FaceOutcome.verified,
        methodOnDevice,
        score,
        outcome == FaceOutcome.review,
      );
}
