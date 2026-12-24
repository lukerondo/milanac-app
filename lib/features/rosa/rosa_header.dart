import 'package:flutter/material.dart';

import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/scene.dart';
import '../../shared/ui.dart';
import '../../shared/wide_layout.dart';
import '../carte/special_cards_repository.dart';
import '../risultati/result_ui.dart' show GoldFadeLine;
import 'member.dart';

/// I reparti nell'ordine in cui li mostra la Rosa: dall'attacco alla porta, come le
/// valutazioni delle squadre in FC e le carte sul palco.
const rosaReparti = {
  'ATT': 'Attacco',
  'CEN': 'Centrocampo',
  'DIF': 'Difesa',
  'POR': 'Porta',
};

/// I giocatori di un reparto ('–' = chi non ha ancora un ruolo).
List<Member> membersIn(Iterable<Member> members, String reparto) => [
  for (final m in members)
    if (repartoOf(m.fieldPosition) == reparto) m,
];

/// La media degli overall come si leggono sulle carte (con il bonus delle speciali): chi
/// non è ancora stato valutato non conta. null se non lo è nessuno.
int? averageOverall(
  Iterable<Member> members,
  Map<String, SpecialCard> special,
) {
  final rated = [
    for (final m in members) ?overallWith(m.overall, special[m.id]),
  ];
  return rated.isEmpty
      ? null
      : (rated.reduce((a, b) => a + b) / rated.length).round();
}

/// La testata della Rosa: la valutazione della squadra in grande sulla curva di notte e
/// quella di ogni reparto, che si tocca per vedere solo i suoi. Scura in tutti e due i
/// temi, come le carte.
class RosaHeader extends StatelessWidget {
  const RosaHeader({
    super.key,
    required this.members,
    required this.special,
    required this.team,
    required this.reparto,
    required this.onReparto,
    required this.side,
  });

  /// I giocatori della squadra scelta (tutti, se non se n'è scelta una).
  final List<Member> members;
  final Map<String, SpecialCard> special;
  final Team? team;

  /// Reparto mostrato (null = tutti).
  final String? reparto;
  final ValueChanged<String?> onReparto;

  /// Margine ai lati, come quello delle carte sotto.
  final double side;

  @override
  Widget build(BuildContext context) {
    final average = averageOverall(members, special);
    final rated = members.where((m) => m.overall != null).length;
    final photos = members.where((m) => m.avatarPath != null).length;
    final count = members.length;
    // Con il testo grande il titolo va sotto al numero invece di stringersi.
    final title = Wrap(
      spacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          average?.toString() ?? '–',
          textScaler: TextScaler.noScaling,
          semanticsLabel: average == null ? 'Nessuna valutazione' : null,
          style: const TextStyle(
            fontFamily: sportFont,
            fontSize: 76,
            fontWeight: FontWeight.w700,
            height: 1.14,
            letterSpacing: -1,
            color: HeroText.accent,
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              team == null ? 'VALUTAZIONE CLUB' : 'VALUTAZIONE ${team!.short}',
              style: const TextStyle(
                fontFamily: sportFont,
                fontSize: 20,
                fontWeight: FontWeight.w600,
                letterSpacing: .4,
                height: 1.3,
                color: HeroText.primary,
              ),
            ),
            Text(
              [
                count == 1 ? '1 giocatore' : '$count giocatori',
                if (rated < count) 'media su $rated',
                if (photos > 0) '$photos con la foto',
              ].join(' · '),
              style: const TextStyle(
                fontSize: 14,
                height: 1.35,
                color: HeroText.secondary,
              ),
            ),
          ],
        ),
      ],
    );
    // Solo i reparti che hanno almeno un giocatore.
    final tiles = Row(
      spacing: 8,
      children: [
        for (final r in rosaReparti.keys)
          if (membersIn(members, r) case final list when list.isNotEmpty)
            Expanded(
              child: _RepartoTile(
                reparto: r,
                average: averageOverall(list, special),
                count: list.length,
                selected: reparto == r,
                onTap: () => onReparto(reparto == r ? null : r),
              ),
            ),
      ],
    );
    return ClipRect(
      child: Stack(
        children: [
          const Positioned.fill(child: _Curva()),
          Padding(
            padding: EdgeInsets.fromLTRB(side, 14, side, 18),
            child: isWideLayout(context)
                ? Row(
                    children: [
                      Expanded(child: title),
                      SizedBox(width: 480, child: tiles),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, const SizedBox(height: 10), tiles],
                  ),
          ),
          const Positioned(left: 0, right: 0, bottom: 0, child: GoldFadeLine()),
        ],
      ),
    );
  }
}

/// Un reparto nella testata: sigla, media e barra d'oro. Un tocco mostra solo i suoi
/// giocatori, un altro li rimette tutti.
class _RepartoTile extends StatelessWidget {
  const _RepartoTile({
    required this.reparto,
    required this.average,
    required this.count,
    required this.selected,
    required this.onTap,
  });
  final String reparto;

  /// null se nel reparto non è valutato nessuno.
  final int? average;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: [
        rosaReparti[reparto]!,
        if (average != null) 'media $average',
        count == 1 ? '1 giocatore' : '$count giocatori',
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: MilanacColors.black.withValues(alpha: selected ? .82 : .62),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? MilanacColors.goldLight
                : MilanacColors.ivory.withValues(alpha: .16),
            width: selected ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 10),
            // Quattro caselle in 320 px: più grande di così il testo non ci sta. E un numero
            // si stringe, mai tagliato: di 79 si leggerebbe 7.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      reparto,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .8,
                        color: selected ? HeroText.accent : HeroText.secondary,
                      ),
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      average?.toString() ?? '–',
                      style: const TextStyle(
                        fontFamily: sportFont,
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: HeroText.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  _GoldGauge(value: (average ?? 0) / 99),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La barra d'oro di un reparto: si riempie la prima volta che compare.
class _GoldGauge extends StatelessWidget {
  const _GoldGauge({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 700),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 4,
        width: double.infinity,
        child: ColoredBox(
          color: MilanacColors.ivory.withValues(alpha: .18),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: v,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [MilanacColors.goldDeep, MilanacColors.goldLight],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// La curva di notte: gli spalti dello stadio in rosso scuro, con il fumo dei fumogeni.
class _Curva extends StatelessWidget {
  const _Curva();

  static const _night = MilanacColors.black;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Scene.fondo,
          image: DecorationImage(
            image: AssetImage(Scene.stadio),
            fit: BoxFit.cover,
            alignment: Alignment(0, .24),
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _night.withValues(alpha: .62),
                const Color(0xFF3A0A10).withValues(alpha: .62),
                _night.withValues(alpha: .82),
              ],
              stops: const [0, .45, 1],
            ),
          ),
          child: const CustomPaint(painter: _SmokePainter()),
        ),
      ),
    ),
  );
}

/// Il fumo rosso sugli spalti: chiazze di luce sfumate, più dense a destra dove non c'è
/// testo.
class _SmokePainter extends CustomPainter {
  const _SmokePainter();

  static const _puffs = [
    (Offset(.94, .3), .52, .5),
    (Offset(.72, .02), .4, .34),
    (Offset(1.02, .85), .42, .36),
    (Offset(.5, .5), .34, .16),
    (Offset(.12, 1.05), .4, .26),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width.clamp(0.0, 620.0);
    for (final (at, radius, power) in _puffs) {
      final center = Offset(at.dx * size.width, at.dy * size.height);
      final r = radius * unit;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFD9333F).withValues(alpha: power),
              const Color(0xFF9E1B26).withValues(alpha: power * .45),
              const Color(0xFF7A0F1C).withValues(alpha: 0),
            ],
            stops: const [0, .45, 1],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(_SmokePainter old) => false;
}
