import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../carta/fut_card_skin.dart' show futCardPathIn;
import 'modules.dart';
import 'perspective_pitch.dart';

/// La formazione che ancora non c'è: il campo con undici carte coperte ("?") e il titolo.
class GhostPitch extends StatelessWidget {
  const GhostPitch({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: const ExcludeSemantics(
          child: RepaintBoundary(
            child: AspectRatio(
              aspectRatio: 1.4,
              child: CustomPaint(painter: _GhostPitchPainter()),
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      // Sui telefoni stretti si stringe: su due righe spingerebbe giù il pulsante.
      const FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          'FORMAZIONE IN ARRIVO',
          style: TextStyle(
            fontFamily: sportFont,
            fontSize: 22,
            fontWeight: FontWeight.w600,
            letterSpacing: .4,
          ),
        ),
      ),
    ],
  );
}

/// Il campo e le undici carte coperte, in piedi sulle posizioni del modulo di partenza.
class _GhostPitchPainter extends CustomPainter {
  const _GhostPitchPainter();

  /// Sopra gli attaccanti il campo vero lascia posto alle carte grandi: qui non serve.
  static const _cut = 34.0;

  @override
  void paint(Canvas canvas, Size box) {
    canvas
      ..clipRRect(
        RRect.fromRectAndRadius(Offset.zero & box, const Radius.circular(18)),
      )
      ..translate(0, -_cut);
    final size = Size(box.width, box.height + _cut);
    const PerspectivePitchPainter().paint(canvas, size);
    final pitch = PitchPerspective(size);
    final slots = [...formationModules[defaultModule]!]
      ..sort((a, b) => a.y.compareTo(b.y));
    for (final slot in slots) {
      final width =
          size.width *
          .115 *
          PitchPerspective.cardScaleAt(pitch.nearness(slot.y));
      final feet = pitch.project(slot.x, slot.y);
      final card = Rect.fromLTWH(
        feet.dx - width / 2,
        feet.dy - width * 1.4,
        width,
        width * 1.4,
      );
      final shape = futCardPathIn(card);
      canvas
        ..drawPath(shape, Paint()..color = const Color(0xE6101010))
        ..drawPath(
          shape,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = MilanacColors.goldLight.withValues(alpha: .75),
        );
      final mark = TextPainter(
        text: TextSpan(
          text: '?',
          style: TextStyle(
            fontFamily: sportFont,
            fontSize: width * .55,
            fontWeight: FontWeight.w600,
            color: MilanacColors.goldLight.withValues(alpha: .85),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      mark
        ..paint(
          canvas,
          card.center - Offset(mark.width / 2, mark.height / 2 + width * .04),
        )
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(_GhostPitchPainter old) => false;
}
