import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/face_policy.dart';

void main() {
  group('FacePolicy from the company document', () {
    test('defaults: off, 0.60, review', () {
      final p = FacePolicy.fromCompany(const {});
      expect(p.required, isFalse);
      expect(p.threshold, 0.60);
      expect(p.failMode, FaceFailMode.review);
    });

    test('reads settings and clamps the threshold', () {
      final p = FacePolicy.fromCompany(const {
        'faceRequired': true,
        'faceThreshold': 0.9,
        'faceFailMode': 'block',
      });
      expect(p.required, isTrue);
      expect(p.threshold, FacePolicy.maxThreshold);
      expect(p.failMode, FaceFailMode.block);
      expect(
        FacePolicy.fromCompany(const {'faceThreshold': 0.1}).threshold,
        FacePolicy.minThreshold,
      );
    });

    test('garbage values fall back to defaults', () {
      final p = FacePolicy.fromCompany(const {
        'faceRequired': 'yes',
        'faceThreshold': 'high',
        'faceFailMode': 'whatever',
      });
      expect(p.required, isFalse);
      expect(p.threshold, 0.60);
      expect(p.failMode, FaceFailMode.review);
    });

    test('a strict company may go up to 0.80', () {
      expect(FacePolicy.maxThreshold, 0.80);
      expect(
        FacePolicy.fromCompany(const {'faceThreshold': 0.7}).threshold,
        0.7,
      );
    });
  });

  group('decide', () {
    const policy = FacePolicy(required: true, threshold: 0.4);

    test('a score at or above the threshold verifies', () {
      expect(policy.decide(score: 0.4, attempt: 1), FaceOutcome.verified);
      expect(policy.decide(score: 0.8, attempt: 3), FaceOutcome.verified);
    });

    test('below the threshold retries until the last attempt', () {
      expect(policy.decide(score: 0.2, attempt: 1), FaceOutcome.retry);
      expect(policy.decide(score: 0.2, attempt: 2), FaceOutcome.retry);
    });

    test('the last failed attempt goes to review or is blocked', () {
      expect(policy.decide(score: 0.2, attempt: 3), FaceOutcome.review);
      const strict = FacePolicy(
        required: true,
        threshold: 0.4,
        failMode: FaceFailMode.block,
      );
      expect(strict.decide(score: 0.2, attempt: 3), FaceOutcome.blocked);
    });

    test('a non-finite score is never a match', () {
      expect(policy.decide(score: double.nan, attempt: 1), FaceOutcome.retry);
    });
  });
}
