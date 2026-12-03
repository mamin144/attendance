import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/core/face_verifier.dart';

void main() {
  const policy = FacePolicy(required: true, threshold: 0.4);
  final template = List<double>.generate(128, (i) => i.isEven ? 1.0 : 0.0);
  final same = List<double>.from(template);
  final other = List<double>.generate(128, (i) => i.isEven ? 0.0 : 1.0);

  test('a match on the first attempt verifies', () {
    final v = FaceVerifier(policy: policy, templates: [template]);
    final step = v.attempt(same);
    expect(step.outcome, FaceOutcome.verified);
    expect(step.result!.verified, isTrue);
    expect(step.result!.score, closeTo(1, 1e-9));
  });

  test('misses retry, then go to review with the best score', () {
    final v = FaceVerifier(policy: policy, templates: [template]);
    expect(v.attempt(other).outcome, FaceOutcome.retry);
    expect(v.attempt(other).result, isNull);
    final last = v.attempt(other);
    expect(last.outcome, FaceOutcome.review);
    expect(last.result!.verified, isFalse);
    expect(last.result!.needsReview, isTrue);
    expect(last.result!.method, FaceCheckResult.methodOnDevice);
  });

  test('no attempts after the session ended', () {
    final v = FaceVerifier(policy: policy, templates: [template]);
    v.attempt(same);
    expect(() => v.attempt(same), throwsStateError);
  });

  test('the score is the best match over all enrolled poses', () {
    final v = FaceVerifier(policy: policy, templates: [other, template]);
    final step = v.attempt(same);
    expect(step.outcome, FaceOutcome.verified);
    expect(step.score, closeTo(1, 1e-9));
  });

  test('at least one template is needed', () {
    expect(
      () => FaceVerifier(policy: policy, templates: const []),
      throwsArgumentError,
    );
  });
}
