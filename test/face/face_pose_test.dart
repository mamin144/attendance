import 'package:attendance/features/face/core/antispoof.dart';
import 'package:attendance/features/face/core/face_math.dart';
import 'package:attendance/features/face/core/face_pose.dart';
import 'package:flutter_test/flutter_test.dart';

/// Five points of a frontal face: eyes y=50, nose y=65, mouth y=80.
List<FacePoint> pts({double noseX = 55, double noseY = 65}) => [
  const FacePoint(40, 50),
  const FacePoint(70, 50),
  FacePoint(noseX, noseY),
  const FacePoint(42, 80),
  const FacePoint(68, 80),
];

void main() {
  group('pitch', () {
    test('ratio is where the nose sits between the eyes and the mouth', () {
      expect(pitchRatio(pts()), closeTo(0.5, 1e-9));
      expect(pitchRatio(pts(noseY: 59)), closeTo(0.3, 1e-9));
    });

    test('degrees are positive when the nose rises (head up)', () {
      expect(pitchDegrees(0.5, baseline: 0.5), closeTo(0, 1e-9));
      expect(pitchDegrees(0.4, baseline: 0.5), greaterThan(10));
      expect(pitchDegrees(0.6, baseline: 0.5), lessThan(-10));
    });

    test('degenerate points give 0', () {
      final flat = List.filled(5, const FacePoint(1, 1));
      expect(pitchRatio(flat), 0.5);
    });
  });

  group('poses', () {
    test('front is near zero on both axes', () {
      expect(FacePose.front.matches(yaw: 3, pitch: -4), isTrue);
      expect(FacePose.front.matches(yaw: 12, pitch: 0), isFalse);
      expect(FacePose.front.matches(yaw: 0, pitch: 14), isFalse);
    });

    test('left/right follow the subject: positive yaw = their left', () {
      expect(FacePose.left.matches(yaw: 20, pitch: 0), isTrue);
      expect(FacePose.left.matches(yaw: -20, pitch: 0), isFalse);
      expect(FacePose.right.matches(yaw: -20, pitch: 0), isTrue);
      expect(FacePose.right.matches(yaw: 10, pitch: 0), isFalse);
    });

    test('a modest 13 degree turn is enough', () {
      expect(FacePose.left.matches(yaw: 13, pitch: 0), isTrue);
      expect(FacePose.right.matches(yaw: -13, pitch: 0), isTrue);
    });

    test('a turn that is too far is refused (bad embedding)', () {
      expect(FacePose.left.matches(yaw: 50, pitch: 0), isFalse);
    });

    test('up/down need pitch and little yaw', () {
      expect(FacePose.up.matches(yaw: 2, pitch: 15), isTrue);
      expect(FacePose.up.matches(yaw: 20, pitch: 15), isFalse);
      expect(FacePose.down.matches(yaw: 0, pitch: -15), isTrue);
      expect(FacePose.down.matches(yaw: 0, pitch: 15), isFalse);
    });
  });

  group('framing', () {
    const w = 480, h = 640;
    FaceBox box(double cx, double cy, double side) => FaceBox(
      left: cx - side / 2,
      top: cy - side / 2,
      width: side,
      height: side * 1.2,
    );

    test('a centered face of good size is ok', () {
      expect(
        frameHint(box: box(240, 300, 200), imageWidth: w, imageHeight: h),
        FaceHint.ok,
      );
    });

    test('small face = come closer, huge face = move back', () {
      expect(
        frameHint(box: box(240, 300, 80), imageWidth: w, imageHeight: h),
        FaceHint.tooFar,
      );
      expect(
        frameHint(box: box(240, 300, 400), imageWidth: w, imageHeight: h),
        FaceHint.tooClose,
      );
    });

    test('a face off to the side must move to the center', () {
      expect(
        frameHint(box: box(100, 300, 200), imageWidth: w, imageHeight: h),
        FaceHint.offCenter,
      );
      expect(
        frameHint(box: box(240, 120, 200), imageWidth: w, imageHeight: h),
        FaceHint.offCenter,
      );
    });
  });

  group('steadiness', () {
    test('needs N close frames in a row', () {
      final s = SteadyTracker(frames: 3, maxMove: 0.03);
      expect(s.add(0.50, 0.50), isFalse);
      expect(s.add(0.51, 0.50), isFalse);
      expect(s.add(0.51, 0.51), isTrue);
    });

    test('a jump restarts the count', () {
      final s = SteadyTracker(frames: 3, maxMove: 0.03);
      s.add(0.5, 0.5);
      s.add(0.5, 0.5);
      expect(s.add(0.6, 0.5), isFalse);
      expect(s.add(0.6, 0.5), isFalse);
      expect(s.add(0.6, 0.5), isTrue);
    });

    test('reset forgets the history', () {
      final s = SteadyTracker(frames: 2, maxMove: 0.03);
      s.add(0.5, 0.5);
      s.reset();
      expect(s.add(0.5, 0.5), isFalse);
    });
  });
}
