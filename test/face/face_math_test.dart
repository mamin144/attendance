import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/face_math.dart';

void main() {
  test('cosine similarity of identical, opposite and orthogonal vectors', () {
    expect(cosineSimilarity([1, 2, 3], [1, 2, 3]), closeTo(1, 1e-9));
    expect(cosineSimilarity([1, 0], [-1, 0]), closeTo(-1, 1e-9));
    expect(cosineSimilarity([1, 0], [0, 5]), closeTo(0, 1e-9));
  });

  test('cosine similarity rejects mismatched or empty vectors', () {
    expect(() => cosineSimilarity([1, 2], [1]), throwsArgumentError);
    expect(() => cosineSimilarity([], []), throwsArgumentError);
    expect(() => cosineSimilarity([0, 0], [1, 1]), throwsArgumentError);
  });

  test('l2 normalize gives a unit vector', () {
    final v = l2Normalize([3, 4]);
    expect(v[0], closeTo(0.6, 1e-9));
    expect(v[1], closeTo(0.8, 1e-9));
  });

  test('average embedding is the normalized mean of normalized samples', () {
    final avg = averageEmbedding([
      [1, 0],
      [0, 10],
    ]);
    expect(avg[0], closeTo(math.sqrt1_2, 1e-9));
    expect(avg[1], closeTo(math.sqrt1_2, 1e-9));
    expect(() => averageEmbedding([]), throwsArgumentError);
    expect(
      () => averageEmbedding([
        [1, 0],
        [1, 0, 0],
      ]),
      throwsArgumentError,
    );
  });

  group('alignment to the 112x112 template', () {
    test('the template maps onto itself', () {
      final t = estimateSimilarity(kFaceTemplate112, kFaceTemplate112);
      for (final p in kFaceTemplate112) {
        final q = t.apply(p);
        expect(q.x, closeTo(p.x, 1e-6));
        expect(q.y, closeTo(p.y, 1e-6));
      }
    });

    test('a scaled, rotated and shifted face maps back to the template', () {
      const angle = 0.3;
      const scale = 2.5;
      final src = [
        for (final p in kFaceTemplate112)
          FacePoint(
            scale * (p.x * math.cos(angle) - p.y * math.sin(angle)) + 40,
            scale * (p.x * math.sin(angle) + p.y * math.cos(angle)) - 7,
          ),
      ];
      final t = estimateSimilarity(src, kFaceTemplate112);
      for (var i = 0; i < src.length; i++) {
        final q = t.apply(src[i]);
        expect(q.x, closeTo(kFaceTemplate112[i].x, 1e-6));
        expect(q.y, closeTo(kFaceTemplate112[i].y, 1e-6));
      }
    });

    test('needs exactly five points on each side', () {
      expect(
        () => estimateSimilarity(
          kFaceTemplate112.take(4).toList(),
          kFaceTemplate112.take(4).toList(),
        ),
        throwsArgumentError,
      );
    });
  });
}
