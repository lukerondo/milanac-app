import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'result_ui.dart' show initialsOf;

/// Il motivo dello scudetto di un avversario.
enum CrestPattern { meta, strisce, banda, fasce, quarti }

/// I colori di un avversario. L'app non ha gli stemmi veri: colori e motivo vengono dal
/// nome, quindi la stessa squadra ha sempre lo stesso scudetto, su tutti i telefoni. Il
/// rosso con il nero non c'è: è il nostro.
@immutable
class OpponentColors {
  const OpponentColors(this.field, this.accent);
  final Color field;
  final Color accent;

  static const _all = [
    OpponentColors(Color(0xFF1F4E9E), Color(0xFFF2F4F7)),
    OpponentColors(Color(0xFF1E7A46), Color(0xFFF2F4F7)),
    OpponentColors(Color(0xFF5B3A9B), Color(0xFFF2F4F7)),
    OpponentColors(Color(0xFFD9722B), Color(0xFF1C2230)),
    OpponentColors(Color(0xFF4E97CC), Color(0xFFF7FAFC)),
    OpponentColors(Color(0xFF1E3A6B), Color(0xFFE0B92E)),
    OpponentColors(Color(0xFF137C7C), Color(0xFFF0EAD8)),
    OpponentColors(Color(0xFF7A2A45), Color(0xFF9CC3E0)),
    OpponentColors(Color(0xFF3A4657), Color(0xFFE9ECEF)),
    OpponentColors(Color(0xFF2E6E4E), Color(0xFFE0B92E)),
    OpponentColors(Color(0xFF6B4A2F), Color(0xFFF0EAD8)),
    OpponentColors(Color(0xFF8A3F8F), Color(0xFFF3DDF2)),
  ];

  /// Un numero stabile dal nome: `hashCode` può cambiare da una versione all'altra. Resta
  /// sotto 2^53 a ogni passo: nel browser i numeri interi più grandi si arrotondano, e lo
  /// scudetto sarebbe diverso da quello sul telefono.
  static int _seed(String name) {
    var h = 7;
    for (final c in name.trim().toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0x3FFFFFFF;
    }
    return h;
  }

  @visibleForTesting
  static int indexOf(String name) => _seed(name) % _all.length;

  static OpponentColors of(String name) => _all[indexOf(name)];

  static CrestPattern patternOf(String name) =>
      CrestPattern.values[(_seed(name) >> 8) % CrestPattern.values.length];
}

/// La forma dello scudetto: spalle appena curve e punta in basso.
Path _shield(Rect r) {
  final w = r.width, h = r.height;
  Offset at(double x, double y) => Offset(r.left + w * x, r.top + h * y);
  void curve(Path p, Offset a, Offset b, Offset c) =>
      p.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
  final path = Path()..moveTo(at(.5, 0).dx, at(.5, 0).dy);
  curve(path, at(.66, .07), at(.82, .09), at(1, .07));
  path.lineTo(at(1, .5).dx, at(1, .5).dy);
  curve(path, at(1, .78), at(.76, .91), at(.5, 1));
  curve(path, at(.24, .91), at(0, .78), at(0, .5));
  path.lineTo(at(0, .07).dx, at(0, .07).dy);
  curve(path, at(.18, .09), at(.34, .07), at(.5, 0));
  return path..close();
}

/// Lo scudetto di un avversario: metallo, i suoi due colori e le iniziali su una fascia
/// scura (leggibili su qualunque colore).
class OpponentCrest extends StatelessWidget {
  const OpponentCrest(this.name, {super.key, this.size = 60});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // Un disegno a misura fissa: il testo grande del telefono non lo cambia.
    child: MediaQuery.withNoTextScaling(
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: CustomPaint(
            size: Size(size * .86, size),
            painter: OpponentCrestPainter(
              colors: OpponentColors.of(name),
              pattern: OpponentColors.patternOf(name),
            ),
            child: SizedBox(
              width: size * .86,
              height: size,
              child: Align(
                alignment: const Alignment(0, -.1),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: size * .1),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      initialsOf(name),
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: sportFont,
                        fontSize: size * .3,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        letterSpacing: size * .012,
                        color: MilanacColors.ivory,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class OpponentCrestPainter extends CustomPainter {
  const OpponentCrestPainter({required this.colors, required this.pattern});
  final OpponentColors colors;
  final CrestPattern pattern;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final box = Offset.zero & size;
    final outer = _shield(box.deflate(s * .02));
    // Cornice d'acciaio.
    canvas.drawPath(
      outer,
      Paint()
        ..shader = ui.Gradient.linear(
          box.topLeft,
          box.bottomRight,
          const [
            Color(0xFFF1F3F6),
            Color(0xFF9AA3AD),
            Color(0xFFDCE1E6),
            Color(0xFF6B747E),
          ],
          const [0, .35, .55, 1],
        ),
    );
    final field = _shield(box.deflate(s * .075));
    canvas
      ..save()
      ..clipPath(field)
      ..drawRect(box, Paint()..color = colors.field);
    _pattern(canvas, box);
    // Luce dall'alto, buio in basso.
    canvas.drawRect(
      box,
      Paint()
        ..shader = ui.Gradient.linear(
          box.topCenter,
          box.bottomCenter,
          [
            Colors.white.withValues(alpha: .22),
            Colors.white.withValues(alpha: 0),
            Colors.black.withValues(alpha: .42),
          ],
          const [0, .4, 1],
        ),
    );
    // La fascia delle iniziali.
    final band = Rect.fromLTRB(0, size.height * .27, s, size.height * .64);
    canvas
      ..drawRect(band, Paint()..color = const Color(0xF0131417))
      ..drawRect(
        Rect.fromLTWH(0, band.top, s, s * .022),
        Paint()..color = colors.accent.withValues(alpha: .9),
      )
      ..drawRect(
        Rect.fromLTWH(0, band.bottom - s * .022, s, s * .022),
        Paint()..color = colors.accent.withValues(alpha: .9),
      )
      ..restore()
      ..drawPath(
        field,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * .025
          ..color = const Color(0xCC0B0B0C),
      );
  }

  void _pattern(Canvas canvas, Rect box) {
    final w = box.width, h = box.height;
    final paint = Paint()..color = colors.accent;
    switch (pattern) {
      case CrestPattern.meta:
        canvas.drawRect(Rect.fromLTWH(w / 2, 0, w / 2, h), paint);
      case CrestPattern.strisce:
        for (final x in const [.2, .52, .84]) {
          canvas.drawRect(Rect.fromLTWH(w * (x - .08), 0, w * .16, h), paint);
        }
      case CrestPattern.banda:
        canvas.drawPath(
          Path()
            ..moveTo(0, h * .02)
            ..lineTo(w * .3, 0)
            ..lineTo(w, h * .82)
            ..lineTo(w * .74, h)
            ..close(),
          paint,
        );
      case CrestPattern.fasce:
        for (final y in const [.12, .72, .92]) {
          canvas.drawRect(Rect.fromLTWH(0, h * (y - .05), w, h * .1), paint);
        }
      case CrestPattern.quarti:
        canvas
          ..drawRect(Rect.fromLTWH(0, 0, w / 2, h * .45), paint)
          ..drawRect(Rect.fromLTWH(w / 2, h * .45, w / 2, h * .55), paint);
    }
  }

  @override
  bool shouldRepaint(OpponentCrestPainter old) =>
      old.colors != colors || old.pattern != pattern;
}
