import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/face_pose.dart';

/// Face ID-style ring of short ticks around the camera circle. Ticks
/// light up clockwise from the top as [progress] grows; while a head
/// [direction] is asked for, the ticks on that side glow and stretch
/// with [pulse] (0..1) to show where to turn.
class FaceRingPainter extends CustomPainter {
  FaceRingPainter({
    required this.progress,
    required this.idle,
    required this.done,
    required this.accent,
    this.direction,
    this.pulse = 0,
    this.ticks = 72,
  });

  final double progress;
  final FacePose? direction;
  final double pulse;
  final int ticks;
  final Color idle;
  final Color done;
  final Color accent;

  /// Screen angle of each direction on the mirrored (selfie) preview:
  /// the person's left shows on the left of the screen.
  static double? angleOf(FacePose? p) => switch (p) {
    FacePose.left => math.pi,
    FacePose.right => 0,
    FacePose.up => -math.pi / 2,
    FacePose.down => math.pi / 2,
    FacePose.front || null => null,
  };

  static const _sector = math.pi / 6;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final lit = (progress.clamp(0.0, 1.0) * ticks).round();
    final target = angleOf(direction);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.5;
    for (var i = 0; i < ticks; i++) {
      final a = -math.pi / 2 + i * 2 * math.pi / ticks;
      var len = r * 0.07;
      var color = i < lit ? done : idle;
      if (target != null) {
        final d = _angleDistance(a, target);
        if (d < _sector) {
          final k = 1 - d / _sector;
          len *= 1 + 0.9 * k * (0.5 + 0.5 * pulse);
          if (i >= lit) color = Color.lerp(idle, accent, k)!;
        }
      }
      final dir = Offset(math.cos(a), math.sin(a));
      paint.color = color;
      canvas.drawLine(c + dir * (r - len), c + dir * r, paint);
    }
  }

  static double _angleDistance(double a, double b) {
    final d = (a - b).abs() % (2 * math.pi);
    return d > math.pi ? 2 * math.pi - d : d;
  }

  @override
  bool shouldRepaint(FaceRingPainter old) =>
      old.progress != progress ||
      old.direction != direction ||
      old.pulse != pulse ||
      old.idle != idle ||
      old.done != done ||
      old.accent != accent;
}
