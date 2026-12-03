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

  factory FaceCheckResult.fromOutcome(FaceOutcome outcome, double score) =>
      FaceCheckResult._(
        outcome == FaceOutcome.verified,
        methodOnDevice,
        score,
        outcome == FaceOutcome.review,
      );
}
