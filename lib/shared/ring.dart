import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Un anello che si riempie da mezzogiorno in senso orario: quanto manca si vede a colpo
/// d'occhio (numeri del profilo, traguardi da prendere).
class RingPainter extends CustomPainter {
  const RingPainter({
    required this.value,
    required this.stroke,
    required this.color,
    required this.track,
  });

  /// Da 0 a 1.
  final double value;
  final double stroke;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(ring, paint..color = track);
    if (value <= 0) return;
    canvas.drawArc(
      ring,
      -math.pi / 2,
      math.pi * 2 * value.clamp(0, 1),
      false,
      paint..color = color,
    );
  }

  @override
  bool shouldRepaint(RingPainter old) =>
      old.value != value ||
      old.stroke != stroke ||
      old.color != color ||
      old.track != track;
}
