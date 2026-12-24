import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'scene.dart';

/// Il palco del club: lo stadio di notte a luci basse dietro le carte. Scuro in tutti e
/// due i temi, come le carte; la luce la accende [StageLightPainter] dove si guarda.
class StageBackdrop extends StatelessWidget {
  const StageBackdrop({super.key, this.alignment = const Alignment(0, -.7)});
  final Alignment alignment;

  static const _night = Color(0xFF0B0B0C);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Scene.fondo,
          // Senza `cacheWidth`: è la stessa immagine della Home, già in memoria.
          image: DecorationImage(
            image: const AssetImage(Scene.stadio),
            fit: BoxFit.cover,
            alignment: alignment,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _night.withValues(alpha: .58),
                _night.withValues(alpha: .5),
                _night.withValues(alpha: .86),
                _night,
              ],
              stops: const [0, .35, .72, 1],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Le luci del palco attorno a un oggetto al centro del riquadro (una carta): i fasci dei
/// riflettori dall'alto, l'alone nel suo colore e il cerchio illuminato per terra.
class StageLightPainter extends CustomPainter {
  const StageLightPainter({
    required this.color,
    required this.object,
    this.rise = 120,
  });

  /// Colore dell'alone (blu per la blu elettrico, oro per le altre).
  final Color color;

  /// Misure dell'oggetto illuminato, al centro del riquadro.
  final Size object;

  /// Quanto stanno in alto i riflettori sopra il riquadro.
  final double rise;

  static const _warm = Color(0xFFFFF1C8);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final floor = Offset(center.dx, center.dy + object.height / 2 + 8);
    _halo(canvas, center);
    for (final (dx, power) in const [(-1.3, .26), (0.0, .42), (1.3, .26)]) {
      _beam(canvas, floor, dx, power);
    }
    _floor(canvas, floor);
  }

  void _halo(Canvas canvas, Offset center) {
    final radius = object.height * .92;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: .5),
            color.withValues(alpha: .24),
            color.withValues(alpha: 0),
          ],
          stops: const [.25, .58, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  /// Un fascio dal riflettore al cerchio per terra: una rete di triangoli con il colore
  /// ai vertici, che sfuma ai lati e verso il basso. Senza sfocature, che costerebbero a
  /// ogni fotogramma mentre si scorrono le carte.
  void _beam(Canvas canvas, Offset floor, double dx, double power) {
    const across = 8, along = 6;
    final lamp = Offset(floor.dx + dx * object.width, -rise);
    final points = <Offset>[], colors = <Color>[], faces = <int>[];
    for (var row = 0; row <= along; row++) {
      final t = row / along;
      final at = Offset.lerp(lamp, floor, t)!;
      final half = 14 + (object.width * .74 - 14) * t;
      for (var col = 0; col <= across; col++) {
        final side = col / across * 2 - 1;
        points.add(at.translate(side * half, 0));
        final soft = math.pow(math.cos(side * math.pi / 2), 2) * (1 - t);
        colors.add(_warm.withValues(alpha: power * soft));
        if (row == along || col == across) continue;
        final i = row * (across + 1) + col, below = i + across + 1;
        faces.addAll([i, i + 1, below, i + 1, below + 1, below]);
      }
    }
    final net = ui.Vertices(
      ui.VertexMode.triangles,
      points,
      colors: colors,
      indices: faces,
    );
    canvas.drawVertices(
      net,
      BlendMode.dst,
      Paint()..blendMode = BlendMode.plus,
    );
    net.dispose();
  }

  /// La pedana: un'ellisse di luce con il filo d'oro, e l'ombra della carta.
  void _floor(Canvas canvas, Offset floor) {
    final rx = object.width * .82, ry = rx * .13;
    final disc = Rect.fromCenter(center: floor, width: rx * 2, height: ry * 2);
    void glow(Rect r, List<Color> colors, List<double> stops) {
      canvas
        ..save()
        ..translate(r.center.dx, r.center.dy)
        ..scale(1, r.height / r.width)
        ..drawCircle(
          Offset.zero,
          r.width / 2,
          Paint()
            ..shader = RadialGradient(colors: colors, stops: stops)
                .createShader(
                  Rect.fromCircle(center: Offset.zero, radius: r.width / 2),
                ),
        )
        ..restore();
    }

    glow(
      disc.inflate(rx * .34),
      [color.withValues(alpha: .34), color.withValues(alpha: 0)],
      const [.3, 1],
    );
    glow(
      disc,
      [
        _warm.withValues(alpha: .62),
        Color.lerp(_warm, color, .6)!.withValues(alpha: .3),
        color.withValues(alpha: .1),
      ],
      const [0, .6, 1],
    );
    canvas.drawOval(
      disc,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          colors: [
            MilanacColors.goldLight.withValues(alpha: .15),
            MilanacColors.goldLight.withValues(alpha: .9),
            MilanacColors.goldLight.withValues(alpha: .15),
          ],
        ).createShader(disc),
    );
    glow(
      Rect.fromCenter(
        center: floor.translate(0, -2),
        width: object.width * .92,
        height: object.width * .1,
      ),
      [
        const Color(0xFF000000).withValues(alpha: .62),
        const Color(0xFF000000).withValues(alpha: 0),
      ],
      const [.3, 1],
    );
  }

  @override
  bool shouldRepaint(StageLightPainter old) =>
      old.color != color || old.object != object || old.rise != rise;
}
