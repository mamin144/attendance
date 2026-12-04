import 'package:attendance/features/face/core/face_pose.dart';
import 'package:attendance/features/face/core/liveness.dart';
import 'package:attendance/features/face/flow/face_flow_controller.dart';
import 'package:attendance/features/face/view/face_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('what the avatar acts out', () {
    test('enrollment: look straight, then a turn either way, then a side', () {
      expect(
        AvatarMotion.forStep(phase: FacePhase.posing, pose: FacePose.front),
        AvatarMotion.straight,
      );
      expect(
        AvatarMotion.forStep(
          phase: FacePhase.posing,
          pose: null,
          anySide: true,
        ),
        AvatarMotion.turnEither,
      );
      expect(
        AvatarMotion.forStep(phase: FacePhase.posing, pose: FacePose.left),
        AvatarMotion.turnLeft,
      );
      expect(
        AvatarMotion.forStep(phase: FacePhase.posing, pose: FacePose.right),
        AvatarMotion.turnRight,
      );
    });

    test('clock-in movements: blink, or a turn to either side', () {
      expect(
        AvatarMotion.forStep(
          phase: FacePhase.liveness,
          challenge: LivenessKind.blink,
        ),
        AvatarMotion.blink,
      );
      expect(
        AvatarMotion.forStep(
          phase: FacePhase.liveness,
          challenge: LivenessKind.turnLeft,
        ),
        AvatarMotion.turnEither,
      );
      expect(
        AvatarMotion.forStep(phase: FacePhase.capturing),
        AvatarMotion.straight,
      );
    });

    test('the head swings the way the person should go on the mirror', () {
      // Mirrored preview: the person's left is the screen's left.
      expect(FaceAvatarPainter.yawAt(AvatarMotion.turnLeft, 0.5), lessThan(-0.5));
      expect(FaceAvatarPainter.yawAt(AvatarMotion.turnRight, 0.5), greaterThan(0.5));
      expect(FaceAvatarPainter.yawAt(AvatarMotion.straight, 0.5), 0);
      expect(FaceAvatarPainter.eyeOpenAt(AvatarMotion.blink, 0.5), lessThan(0.2));
    });
  });

  testWidgets('the demo loops through the three enrollment steps', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FaceAvatar.demo(
            key: Key('demo'),
            captions: ['one', 'two', 'three'],
          ),
        ),
      ),
    );
    expect(find.text('one'), findsOneWidget);
    await tester.pump(FaceAvatar.demoStep);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('two'), findsOneWidget);
    await tester.pump(FaceAvatar.demoStep);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('three'), findsOneWidget);
    await tester.pump(FaceAvatar.demoStep);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('one'), findsOneWidget);
  });
}
