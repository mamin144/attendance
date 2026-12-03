/// What a company does after the last failed face attempt.
enum FaceFailMode { review, block }

/// Result of one verification attempt.
enum FaceOutcome { verified, retry, review, blocked }

/// Per-company face-check settings (companies/{id}: faceRequired,
/// faceThreshold, faceFailMode) and the pass/retry/review decision.
class FacePolicy {
  static const defaultThreshold = 0.60;
  static const minThreshold = 0.30;
  static const maxThreshold = 0.80;
  static const maxAttempts = 3;

  final bool required;
  final double threshold;
  final FaceFailMode failMode;

  const FacePolicy({
    this.required = false,
    this.threshold = defaultThreshold,
    this.failMode = FaceFailMode.review,
  });

  factory FacePolicy.fromCompany(Map<String, dynamic> data) {
    final t = data['faceThreshold'];
    return FacePolicy(
      required: data['faceRequired'] == true,
      threshold: t is num && t.isFinite
          ? t.toDouble().clamp(minThreshold, maxThreshold)
          : defaultThreshold,
      failMode: data['faceFailMode'] == 'block'
          ? FaceFailMode.block
          : FaceFailMode.review,
    );
  }

  /// [attempt] counts from 1.
  FaceOutcome decide({required double score, required int attempt}) {
    if (score.isFinite && score >= threshold) return FaceOutcome.verified;
    if (attempt < maxAttempts) return FaceOutcome.retry;
    return failMode == FaceFailMode.block
        ? FaceOutcome.blocked
        : FaceOutcome.review;
  }
}
