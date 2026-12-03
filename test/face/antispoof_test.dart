import 'dart:math' as math;
import 'dart:typed_data';

import 'package:attendance/features/face/core/antispoof.dart';
import 'package:flutter_test/flutter_test.dart';

/// Interleaved RGB image where every pixel's red = x, green = y, blue = 7.
Uint8List _ramp(int w, int h) {
  final out = Uint8List(w * h * 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 3;
      out[i] = x;
      out[i + 1] = y;
      out[i + 2] = 7;
    }
  }
  return out;
}

void main() {
  group('anti-spoof crop (MiniFASNet preprocessing)', () {
    test('output is 1x3x80x80, planar BGR, raw 0..255', () {
      final img = _ramp(200, 200);
      final t = antiSpoofInput(
        rgb: img,
        width: 200,
        height: 200,
        box: const FaceBox(left: 80, top: 80, width: 40, height: 40),
        scale: 1,
      );
      expect(t, hasLength(3 * 80 * 80));
      const plane = 80 * 80;
      // Blue first: constant 7.
      expect(t[0], 7);
      expect(t[plane - 1], 7);
      // Green plane follows y, red plane follows x, both inside the box.
      expect(t[plane], inInclusiveRange(80, 81));
      expect(t[2 * plane], inInclusiveRange(80, 81));
      expect(t[2 * plane + 79], inInclusiveRange(118, 120));
      expect(t[plane + 79 * 80], inInclusiveRange(118, 120));
    });

    test('the crop grows around the box centre by the scale', () {
      final img = _ramp(250, 250);
      final t = antiSpoofInput(
        rgb: img,
        width: 250,
        height: 250,
        box: const FaceBox(left: 100, top: 100, width: 40, height: 40),
        scale: 2.7,
      );
      // 40 * 2.7 = 108 wide around centre 120 -> x from 66 to 174.
      const plane = 80 * 80;
      expect(t[2 * plane], inInclusiveRange(65, 67));
      expect(t[2 * plane + 79], inInclusiveRange(172, 174));
    });

    test('the scale shrinks so the crop stays inside the frame', () {
      final img = _ramp(120, 120);
      final t = antiSpoofInput(
        rgb: img,
        width: 120,
        height: 120,
        box: const FaceBox(left: 20, top: 20, width: 80, height: 80),
        scale: 4,
      );
      const plane = 80 * 80;
      expect(t[2 * plane], greaterThanOrEqualTo(0));
      expect(t[2 * plane + 79], lessThanOrEqualTo(119));
    });

    test('an empty box is refused', () {
      expect(
        () => antiSpoofInput(
          rgb: _ramp(10, 10),
          width: 10,
          height: 10,
          box: const FaceBox(left: 1, top: 1, width: 0, height: 4),
          scale: 2.7,
        ),
        throwsArgumentError,
      );
    });
  });

  group('real-face score', () {
    test('softmax probability of class 1 (real)', () {
      expect(realProbability([0, 10, 0]), greaterThan(0.99));
      expect(realProbability([10, 0, 0]), lessThan(0.01));
      expect(realProbability([1, 1, 1]), closeTo(1 / 3, 1e-9));
    });

    test('two models are averaged', () {
      final s = combinedRealScore([
        [0, 10, 0],
        [10, 0, 0],
      ]);
      expect(s, closeTo(0.5, 0.01));
    });

    test('large logits stay finite', () {
      expect(realProbability([1000, 1001, 999]).isFinite, isTrue);
      expect(realProbability([double.nan, 1, 1]), 0);
    });

    test('box from points covers them all', () {
      final b = FaceBox.around(const [
        (10.0, 20.0),
        (50.0, 5.0),
        (30.0, 60.0),
      ]);
      expect(b.left, 10);
      expect(b.top, 5);
      expect(b.width, 40);
      expect(b.height, 55);
      expect(math.max(b.width, b.height), 55);
    });
  });
}
