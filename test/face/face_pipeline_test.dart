import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/face_math.dart';
import 'package:attendance/features/face/core/face_pipeline.dart';

class _Fake implements FaceModelRunner {
  Float32List? seen;
  @override
  Future<Float32List> run(Float32List input) async {
    seen = input;
    return Float32List.fromList(List.filled(128, 2));
  }
}

void main() {
  test('aligns, builds the SFace tensor and normalizes the output', () async {
    final runner = _Fake();
    final rgb = Uint8List(112 * 112 * 3)..fillRange(0, 112 * 112 * 3, 7);
    final e = await embedFace(
      rgb: rgb,
      width: 112,
      height: 112,
      points: kFaceTemplate112,
      runner: runner,
    );
    expect(runner.seen!.length, 3 * 112 * 112);
    expect(runner.seen![5000], 7);
    expect(e.length, 128);
    final norm = e.fold<double>(0, (s, x) => s + x * x);
    expect(norm, closeTo(1, 1e-6));
  });

  test('a model output of the wrong size is an error', () async {
    final bad = _Bad();
    expect(
      () => embedFace(
        rgb: Uint8List(112 * 112 * 3),
        width: 112,
        height: 112,
        points: kFaceTemplate112,
        runner: bad,
      ),
      throwsStateError,
    );
  });
}

class _Bad implements FaceModelRunner {
  @override
  Future<Float32List> run(Float32List input) async => Float32List(10);
}
