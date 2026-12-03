import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/yuv.dart';

/// 2x2 NV21 frame: 4 Y values then one interleaved V,U pair.
Uint8List nv21(List<int> y, {int v = 128, int u = 128}) =>
    Uint8List.fromList([...y, v, u]);

void main() {
  test('grey NV21 (neutral chroma) gives R=G=B=Y', () {
    final f = nv21ToRgbUpright(nv21([10, 50, 100, 200]), 2, 2, 0);
    expect(f.width, 2);
    expect(f.height, 2);
    expect(f.rgb, [10, 10, 10, 50, 50, 50, 100, 100, 100, 200, 200, 200]);
  });

  test('strong V makes it red, strong U makes it blue', () {
    final red = nv21ToRgbUpright(nv21([128, 128, 128, 128], v: 255), 2, 2, 0);
    expect(red.rgb[0], greaterThan(red.rgb[2]));
    final blue = nv21ToRgbUpright(nv21([128, 128, 128, 128], u: 255), 2, 2, 0);
    expect(blue.rgb[2], greaterThan(blue.rgb[0]));
  });

  test('rotation 90 turns a 2x2 clockwise and swaps sizes', () {
    // Y: a b / c d  ->  rotated 90° cw: c a / d b
    final f = nv21ToRgbUpright(nv21([1, 2, 3, 4]), 2, 2, 90);
    expect([for (var i = 0; i < 4; i++) f.rgb[i * 3]], [3, 1, 4, 2]);
  });

  test('rotation 270 on a wide frame makes it tall', () {
    final y = List<int>.generate(4 * 2, (i) => i * 10);
    final bytes = Uint8List.fromList([...y, 128, 128, 128, 128]);
    final f = nv21ToRgbUpright(bytes, 4, 2, 270);
    expect(f.width, 2);
    expect(f.height, 4);
    // 270 cw (= 90 ccw): top-left of output is the top-right of input.
    expect(f.rgb[0], 30);
  });

  test('bad sizes and rotations are refused', () {
    expect(() => nv21ToRgbUpright(Uint8List(3), 2, 2, 0), throwsArgumentError);
    expect(
      () => nv21ToRgbUpright(nv21([1, 2, 3, 4]), 2, 2, 45),
      throwsArgumentError,
    );
  });
}
