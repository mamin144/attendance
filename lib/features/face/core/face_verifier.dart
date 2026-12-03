import 'face_check_result.dart';
import 'face_math.dart';
import 'face_policy.dart';

class FaceStep {
  final FaceOutcome outcome;

  /// Set once the session is over (verified, review or blocked).
  final FaceCheckResult? result;
  final double score;
  const FaceStep(this.outcome, this.score, this.result);
}

/// One check-in/out face session: up to [FacePolicy.maxAttempts] live
/// embeddings compared with the enrolled [template].
class FaceVerifier {
  FaceVerifier({required this.policy, required this.template});

  final FacePolicy policy;
  final List<double> template;
  int _attempts = 0;
  double _best = double.negativeInfinity;
  bool _done = false;

  FaceStep attempt(List<double> live) {
    if (_done) throw StateError('face session already finished');
    _attempts++;
    final score = cosineSimilarity(live, template);
    if (score > _best) _best = score;
    final outcome = policy.decide(score: score, attempt: _attempts);
    if (outcome == FaceOutcome.retry) return FaceStep(outcome, score, null);
    _done = true;
    final kept = outcome == FaceOutcome.verified ? score : _best;
    return FaceStep(outcome, score, FaceCheckResult.fromOutcome(outcome, kept));
  }
}
