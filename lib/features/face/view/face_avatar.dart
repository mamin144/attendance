import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/face_pose.dart';
import '../core/liveness.dart';
import '../flow/face_flow_controller.dart';

/// A movement the avatar acts out, so a person sees what to do instead
/// of reading it.
enum AvatarMotion {
  straight,
  turnLeft,
  turnRight,
  turnEither,
  blink;

  /// The motion for the step the face flow is on.
  static AvatarMotion forStep({
    required FacePhase phase,
    FacePose? pose,
    bool anySide = false,
    LivenessKind? challenge,
  }) {
    if (phase == FacePhase.liveness) {
      return challenge == LivenessKind.blink
          ? AvatarMotion.blink
          : AvatarMotion.turnEither;
    }
    if (phase == FacePhase.posing) {
      if (anySide) return AvatarMotion.turnEither;
      return switch (pose) {
        FacePose.left => AvatarMotion.turnLeft,
        FacePose.right => AvatarMotion.turnRight,
        _ => AvatarMotion.straight,
      };
    }
    return AvatarMotion.straight;
  }
}

/// A simple animated head that does the movement asked for: looks
/// straight, turns to a side and holds, or blinks. [FaceAvatar.demo]
/// loops through the enrollment steps with a caption under each.
class FaceAvatar extends StatefulWidget {
  const FaceAvatar({super.key, required this.motion, this.size = 72})
    : captions = null;

  /// Loops: look straight, turn to one side, turn to the other side.
  const FaceAvatar.demo({super.key, required this.captions, this.size = 150})
    : motion = AvatarMotion.straight;

  final AvatarMotion motion;
  final double size;

  /// Demo only: one caption per step (straight, one side, other side).
  final List<String>? captions;

  /// How long the demo stays on each step.
  static const demoStep = Duration(milliseconds: 2400);
  static const _demo = [
    AvatarMotion.straight,
    AvatarMotion.turnLeft,
    AvatarMotion.turnRight,
  ];

  @override
  State<FaceAvatar> createState() => _FaceAvatarState();
}

class _FaceAvatarState extends State<FaceAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _cycle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();
  Timer? _demoTimer;
  int _demoIndex = 0;

  @override
  void initState() {
    super.initState();
    if (widget.captions != null) {
      _demoTimer = Timer.periodic(FaceAvatar.demoStep, (_) {
        if (!mounted) return;
        setState(() => _demoIndex = (_demoIndex + 1) % FaceAvatar._demo.length);
        _cycle.forward(from: 0);
        _cycle.repeat();
      });
    }
  }

  @override
  void dispose() {
    _demoTimer?.cancel();
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final captions = widget.captions;
    final motion = captions == null
        ? widget.motion
        : FaceAvatar._demo[_demoIndex];
    final scheme = Theme.of(context).colorScheme;
    final head = SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _cycle,
        builder: (_, _) => CustomPaint(
          painter: FaceAvatarPainter(
            motion: motion,
            t: _cycle.value,
            skin: const Color(0xFFF2C9A0),
            line: const Color(0xFF3B2A20),
            accent: scheme.primary,
          ),
        ),
      ),
    );
    if (captions == null) return head;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        head,
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Text(
            captions[_demoIndex % captions.length],
            key: ValueKey(_demoIndex),
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: Colors.white),
          ),
        ),
      ],
    );
  }
}

/// Draws the head at time [t] (0..1) of one motion cycle.
class FaceAvatarPainter extends CustomPainter {
  FaceAvatarPainter({
    required this.motion,
    required this.t,
    required this.skin,
    required this.line,
    required this.accent,
  });

  final AvatarMotion motion;
  final double t;
  final Color skin;
  final Color line;
  final Color accent;

  /// Turn, -1 (screen left) .. 1 (screen right), on the mirrored
  /// preview: the person's left is the screen's left. A turn eases out,
  /// holds, and comes back.
  static double yawAt(AvatarMotion m, double t) {
    double swing(double t) {
      if (t < 0.25) return Curves.easeOut.transform(t / 0.25);
      if (t < 0.75) return 1;
      return 1 - Curves.easeIn.transform((t - 0.75) / 0.25);
    }

    return switch (m) {
      AvatarMotion.turnLeft => -swing(t),
      AvatarMotion.turnRight => swing(t),
      AvatarMotion.turnEither => t < 0.5 ? -swing(t * 2) : swing((t - 0.5) * 2),
      _ => 0,
    };
  }

  /// Eye openness 0..1; a blink shuts the eyes in the middle of a cycle.
  static double eyeOpenAt(AvatarMotion m, double t) {
    if (m != AvatarMotion.blink) return 1;
    final d = (t - 0.5).abs();
    return d < 0.08 ? 0.05 : (d < 0.16 ? (d - 0.08) / 0.08 : 1);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final c = Offset(w / 2, h / 2);
    final r = w * 0.36;
    final yaw = yawAt(motion, t);
    final open = eyeOpenAt(motion, t);
    final shift = yaw * r * 0.45;

    // Head: narrows a little as it turns.
    final head = Rect.fromCenter(
      center: c + Offset(yaw * r * 0.05, 0),
      width: r * 2 * (1 - 0.12 * yaw.abs()),
      height: r * 2.3,
    );
    canvas.drawOval(head, Paint()..color = skin);
    canvas.drawOval(
      head,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.02,
    );

    // Ear on the side that comes into view.
    if (yaw.abs() > 0.2) {
      final side = -yaw.sign;
      canvas.drawOval(
        Rect.fromCenter(
          center: c + Offset(side * head.width / 2, h * 0.02),
          width: r * 0.28 * yaw.abs(),
          height: r * 0.5,
        ),
        Paint()..color = skin.withValues(alpha: 0.9),
      );
    }

    final ink = Paint()..color = line;
    // Eyes.
    for (final dx in [-0.38, 0.38]) {
      final squeeze = 1 - 0.35 * (yaw.abs()) * ((dx * yaw) < 0 ? 1 : 0);
      canvas.drawOval(
        Rect.fromCenter(
          center: c + Offset(dx * r * squeeze + shift, -r * 0.2),
          width: r * 0.22 * squeeze,
          height: math.max(r * 0.03, r * 0.24 * open),
        ),
        ink,
      );
    }
    // Nose: moves furthest with the turn.
    final nose = Path()
      ..moveTo(c.dx + shift * 1.3, c.dy - r * 0.05)
      ..lineTo(c.dx + shift * 1.6 + yaw.sign * r * 0.12, c.dy + r * 0.25)
      ..lineTo(c.dx + shift * 1.3, c.dy + r * 0.3);
    canvas.drawPath(
      nose,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.02
        ..strokeCap = StrokeCap.round,
    );
    // Mouth.
    canvas.drawArc(
      Rect.fromCenter(
        center: c + Offset(shift, r * 0.6),
        width: r * 0.6 * (1 - 0.2 * yaw.abs()),
        height: r * 0.25,
      ),
      0.2,
      math.pi - 0.4,
      false,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.02
        ..strokeCap = StrokeCap.round,
    );

    // Arrow showing where to turn.
    if (yaw.abs() > 0.05) {
      final dir = yaw.sign;
      final y = h * 0.1;
      final x0 = c.dx, x1 = c.dx + dir * w * 0.3;
      final arrow = Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.03
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(x0, y), Offset(x1, y), arrow);
      canvas.drawLine(
        Offset(x1, y),
        Offset(x1 - dir * w * 0.07, y - w * 0.05),
        arrow,
      );
      canvas.drawLine(
        Offset(x1, y),
        Offset(x1 - dir * w * 0.07, y + w * 0.05),
        arrow,
      );
    }
  }

  @override
  bool shouldRepaint(FaceAvatarPainter old) =>
      old.t != t || old.motion != motion;
}
