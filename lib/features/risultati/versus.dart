import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/ui.dart' show AppCard, HeroText;
import 'opponent_crest.dart';

/// Le sfide disegnate come locandine: il fondo rossonero contro i colori
/// dell'avversario, gli stemmi e i nomi ai lati dell'orario o del punteggio.

/// Le scritte sopra una locandina: sempre scura, quindi avorio e oro fissi.
const posterLabel = TextStyle(
  color: HeroText.secondary,
  fontSize: 13,
  fontWeight: FontWeight.w700,
  letterSpacing: 1.3,
);
const posterName = TextStyle(
  fontFamily: sportFont,
  fontWeight: FontWeight.w600,
  fontSize: 17,
  height: 1.15,
  letterSpacing: .4,
  color: HeroText.primary,
);

/// Una squadra della sfida: lo stemma e il nome.
class FixtureSide {
  const FixtureSide(this.name, this.crest);
  final String name;
  final Widget crest;
}

/// Le due squadre con gli stemmi ai lati di [middle] (orario o punteggio).
class Fixture extends StatelessWidget {
  const Fixture({
    super.key,
    required this.home,
    required this.away,
    required this.middle,
  });
  final FixtureSide home;
  final FixtureSide away;
  final Widget middle;

  @override
  Widget build(BuildContext context) => Semantics(
    // Una voce sola per il lettore di schermo: gli stemmi sono solo un disegno.
    label: '${home.name} contro ${away.name}',
    excludeSemantics: true,
    // Gli stemmi su una riga e i nomi sotto: restano allineati anche se un nome va a capo
    // e l'altro no.
    child: Table(
      columnWidths: const {1: IntrinsicColumnWidth()},
      children: [
        TableRow(
          children: [
            _middle(Center(child: home.crest)),
            _middle(
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: middle,
              ),
            ),
            _middle(Center(child: away.crest)),
          ],
        ),
        TableRow(
          children: [
            TeamName(home.name.toUpperCase()),
            const SizedBox.shrink(),
            TeamName(away.name.toUpperCase()),
          ],
        ),
      ],
    ),
  );

  static Widget _middle(Widget child) => TableCell(
    verticalAlignment: TableCellVerticalAlignment.middle,
    child: child,
  );
}

/// Il nome sotto lo stemma: va a capo tra le parole, mai in mezzo. Se una parola non ci sta
/// (schermo stretto, testo ingrandito) rimpicciolisce quanto basta, ma la riga resta alta
/// uguale.
class TeamName extends StatelessWidget {
  const TeamName(this.name, {super.key, this.style = posterName});
  final String name;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final word = TextPainter(
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        // Ogni parola su una riga: la larghezza è quella della più lunga.
        text: TextSpan(text: name.replaceAll(' ', '\n'), style: style),
      )..layout();
      final fit = box.maxWidth / (word.width + 1);
      word.dispose();
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: fit < 1
              ? style.apply(
                  fontSizeFactor: fit,
                  letterSpacingFactor: fit,
                  heightFactor: 1 / fit,
                )
              : style,
        ),
      );
    },
  );
}

/// Una sfida in poche righe, per i moduli: scudetto dell'avversario, squadre e sotto
/// [lines] (competizione, giorno).
class FixtureSummary extends StatelessWidget {
  const FixtureSummary({
    super.key,
    required this.team,
    required this.opponent,
    required this.lines,
    this.action,
  });

  /// null = ancora da scegliere.
  final Team? team;
  final String opponent;
  final List<String> lines;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppCard(
      padding: EdgeInsets.fromLTRB(12, 10, action == null ? 12 : 4, 10),
      child: Row(
        children: [
          OpponentCrest(opponent, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  team == null ? 'vs $opponent' : '${team!.label} – $opponent',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                for (final line in lines)
                  Text(
                    '${line[0].toUpperCase()}${line.substring(1)}',
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                  ),
              ],
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// Il fondo di una sfida, come le locandine di FC: da una parte le strisce rossonere,
/// dall'altra il colore dell'avversario, divise da un taglio d'oro. Sempre scuro.
class VersusBackdrop extends StatelessWidget {
  const VersusBackdrop({
    super.key,
    required this.opponent,
    this.usFirst = true,
  });

  /// null = non si sa ancora chi è: un colore neutro.
  final String? opponent;

  /// Noi a sinistra (in casa) o a destra (in trasferta).
  final bool usFirst;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.infinite,
      painter: VersusPainter(
        opponent: opponent == null
            ? MilanacColors.surfaceHigh
            : OpponentColors.of(opponent!).field,
        usFirst: usFirst,
      ),
    ),
  );
}

class VersusPainter extends CustomPainter {
  const VersusPainter({required this.opponent, required this.usFirst});
  final Color opponent;
  final bool usFirst;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(box)
      ..drawRect(box, Paint()..color = const Color(0xFF0E0D0D));
    // Il taglio: pende verso destra, al centro del riquadro.
    final lean = size.height * .13;
    final top = Offset(size.width / 2 + lean, 0);
    final bottom = Offset(size.width / 2 - lean, size.height);
    final left = Path()
      ..moveTo(0, 0)
      ..lineTo(top.dx, 0)
      ..lineTo(bottom.dx, size.height)
      ..lineTo(0, size.height)
      ..close();
    final right = Path()
      ..moveTo(top.dx, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(bottom.dx, size.height)
      ..close();
    _us(canvas, size, usFirst ? left : right);
    _them(canvas, size, usFirst ? right : left);
    // Il centro più scuro: lì stanno punteggio e orario.
    canvas.drawRect(
      box,
      Paint()
        ..shader = ui.Gradient.radial(box.center, size.width * .34, [
          const Color(0xFF0B0B0C).withValues(alpha: .82),
          const Color(0xFF0B0B0C).withValues(alpha: 0),
        ]),
    );
    // Il taglio si interrompe al centro: non deve passare sopra il punteggio.
    const off = Color(0x00E8C96A), on = MilanacColors.goldLight;
    const slash = [off, on, off, off, on, off];
    const stops = [0.0, .16, .34, .6, .76, 1.0];
    canvas
      ..drawLine(
        top,
        bottom,
        Paint()
          ..strokeWidth = 9
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7)
          ..shader = ui.Gradient.linear(top, bottom, [
            for (final c in slash) c.withValues(alpha: c.a * .55),
          ], stops),
      )
      ..drawLine(
        top,
        bottom,
        Paint()
          ..strokeWidth = 1.6
          ..shader = ui.Gradient.linear(top, bottom, slash, stops),
      )
      // In basso si perde nel fondo della card.
      ..drawRect(
        box,
        Paint()
          ..shader = ui.Gradient.linear(
            box.topCenter,
            box.bottomCenter,
            // Un velo in cima, dietro l'etichetta: si legge su ogni colore.
            const [
              Color(0x990E0D0D),
              Color(0x1A0E0D0D),
              Color(0x1A0E0D0D),
              _floor,
            ],
            const [0, .24, .45, 1],
          ),
      )
      ..restore();
  }

  static const _floor = Color(0xF20E0D0D);

  /// Le nostre strisce rossonere, illuminate dal bordo.
  void _us(Canvas canvas, Size size, Path side) {
    canvas
      ..save()
      ..clipPath(side);
    final band = size.width / 15;
    for (var i = 0; i * band < size.width; i++) {
      canvas.drawRect(
        Rect.fromLTWH(i * band, 0, band, size.height),
        Paint()
          ..color = i.isEven
              ? const Color(0xFF7E1118)
              : const Color(0xFF120D0D),
      );
    }
    final edge = usFirst ? Offset.zero : Offset(size.width, 0);
    canvas
      ..drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.radial(edge, size.width * .62, [
            const Color(0x00000000),
            const Color(0xB30E0D0D),
          ]),
      )
      ..restore();
  }

  void _them(Canvas canvas, Size size, Path side) {
    final edge = usFirst ? Offset(size.width, 0) : Offset.zero;
    canvas
      ..save()
      ..clipPath(side)
      ..drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.radial(edge, size.width * .68, [
            Color.lerp(opponent, Colors.black, .22)!,
            Color.lerp(opponent, const Color(0xFF0E0D0D), .86)!,
          ]),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(VersusPainter old) =>
      old.opponent != opponent || old.usFirst != usFirst;
}
