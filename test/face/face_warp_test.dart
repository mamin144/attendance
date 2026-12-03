import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/face_math.dart';
import 'package:attendance/features/face/core/face_warp.dart';

void main() {
  test('inverse undoes the transform', () {
    const t = SimilarityTransform(1.3, -0.4, 12, -5);
    final p = t.inverse().apply(t.apply(const FacePoint(30, 70)));
    expect(p.x, closeTo(30, 1e-9));
    expect(p.y, closeTo(70, 1e-9));
  });

  test('identity warp of a 112x112 image copies it', () {
    final rgb = Uint8List(112 * 112 * 3);
    for (var i = 0; i < rgb.length; i++) {
      rgb[i] = i % 251;
    }
    final out = warpTo112(
      rgb: rgb,
      width: 112,
      height: 112,
      toAligned: const SimilarityTransform(1, 0, 0, 0),
    );
    expect(out, rgb);
  });

  test('pixels outside the source are black', () {
    final rgb = Uint8List.fromList(List.filled(4 * 4 * 3, 200));
    final out = warpTo112(
      rgb: rgb,
      width: 4,
      height: 4,
      toAligned: const SimilarityTransform(1, 0, 0, 0),
    );
    expect(out.sublist(0, 3), [200, 200, 200]);
    expect(out.sublist(out.length - 3), [0, 0, 0]);
  });

  // OpenCV FaceRecognizerSF: blobFromImage(aligned, 1, 112x112, 0,
  // swapRB=true) on a BGR Mat, i.e. planar RGB, raw 0..255.
  test('SFace input is planar RGB float in 0..255', () {
    final rgb = Uint8List(112 * 112 * 3);
    rgb[0] = 10; // R of pixel 0
    rgb[1] = 20; // G
    rgb[2] = 30; // B
    final t = toSFaceInput(rgb);
    expect(t.length, 3 * 112 * 112);
    expect(t[0], 10); // R plane first
    expect(t[112 * 112], 20); // G plane
    expect(t[2 * 112 * 112], 30); // B plane
  });

  test('wrong buffer sizes are refused', () {
    expect(
      () => warpTo112(
        rgb: Uint8List(5),
        width: 2,
        height: 2,
        toAligned: const SimilarityTransform(1, 0, 0, 0),
      ),
      throwsArgumentError,
    );
    expect(() => toSFaceInput(Uint8List(3)), throwsArgumentError);
  });
}
