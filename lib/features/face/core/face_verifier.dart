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
/// embeddings, each scored as its best match over the enrolled
/// [templates] (overall mean plus one per enrolled head pose).
class FaceVerifier {
  FaceVerifier({required this.policy, required this.templates}) {
    if (templates.isEmpty) throw ArgumentError('no enrolled template');
  }

  final FacePolicy policy;
  final List<List<double>> templates;
  int _attempts = 0;
  double _best = double.negativeInfinity;
  bool _done = false;

  FaceStep attempt(List<double> live) {
    if (_done) throw StateError('face session already finished');
    _attempts++;
    var score = double.negativeInfinity;
    for (final t in templates) {
      final s = cosineSimilarity(live, t);
      if (s > score) score = s;
    }
    if (score > _best) _best = score;
    final outcome = policy.decide(score: score, attempt: _attempts);
    if (outcome == FaceOutcome.retry) return FaceStep(outcome, score, null);
    _done = true;
    final kept = outcome == FaceOutcome.verified ? score : _best;
    return FaceStep(outcome, score, FaceCheckResult.fromOutcome(outcome, kept));
  }
}
