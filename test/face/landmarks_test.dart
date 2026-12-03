import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/face_math.dart';
import 'package:attendance/features/face/core/landmarks.dart';

void main() {
  test('five points come out in template order whatever the input order', () {
    final p = fivePoints(
      eyes: const [FacePoint(70, 50), FacePoint(40, 52)],
      nose: const FacePoint(55, 70),
      mouthCorners: const [FacePoint(72, 90), FacePoint(42, 91)],
    );
    expect(p.map((e) => e.x).toList(), [40, 70, 55, 42, 72]);
  });

  test('yaw: centered nose is ~0, nose toward image right is positive', () {
    FacePoint n(double x) => FacePoint(x, 70);
    List<FacePoint> face(double noseX) => fivePoints(
      eyes: const [FacePoint(40, 50), FacePoint(70, 50)],
      nose: n(noseX),
      mouthCorners: const [FacePoint(42, 90), FacePoint(68, 90)],
    );
    expect(estimateYawDegrees(face(55)).abs(), lessThan(1));
    expect(estimateYawDegrees(face(65)), greaterThan(20));
    expect(estimateYawDegrees(face(45)), lessThan(-20));
  });

  test('rgba to rgb drops alpha', () {
    final rgb = rgbaToRgb(Uint8List.fromList([1, 2, 3, 255, 4, 5, 6, 0]));
    expect(rgb, [1, 2, 3, 4, 5, 6]);
    expect(() => rgbaToRgb(Uint8List(5)), throwsArgumentError);
  });
}
