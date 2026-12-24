import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../shared/ring.dart';
import '../../shared/ui.dart';
import 'card_stats.dart';

/// I numeri nel club: tre anelli per le percentuali (presenze, puntualità, vittorie) e
/// sotto quello che si conta (serate, gol, mesi).
class ClubNumbers extends StatelessWidget {
  const ClubNumbers({super.key, required this.stats});
  final CardStats stats;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final rings = [
      ('Presenze', stats.presence),
      ('Puntualità', stats.punctuality),
      ('Vittorie', stats.winRate),
    ];
    final counts = [
      ('${stats.nights}', stats.nights == 1 ? 'Serata' : 'Serate'),
      ('${stats.goals}', 'Gol'),
      ('${stats.months}', stats.months == 1 ? 'Mese' : 'Mesi'),
    ];
    return AppCard(
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 12),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, box) {
              // Con il testo grande due anelli per riga: le etichette non si spezzano.
              final perRow = MediaQuery.textScalerOf(context).scale(1) > 1.3
                  ? 2
                  : 3;
              return Wrap(
                alignment: WrapAlignment.center,
                runSpacing: 12,
                children: [
                  for (final (label, value) in rings)
                    SizedBox(
                      width: (box.maxWidth / perRow).floorToDouble(),
                      child: _Ring(label: label, percent: value),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          const Divider(indent: 8, endIndent: 8),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (value, label) in counts)
                Expanded(
                  child: MergeSemantics(
                    child: Column(
                      children: [
                        Text(
                          value,
                          style: const TextStyle(
                            fontFamily: sportFont,
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                        ),
                        Text(
                          label,
                          style: TextStyle(fontSize: 13, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Un anello con la percentuale al centro. Senza dati resta vuoto, con un trattino: uno 0%
/// direbbe una cosa non vera.
class _Ring extends StatelessWidget {
  const _Ring({required this.label, required this.percent});
  final String label;
  final int? percent;

  static const _size = 80.0;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Semantics(
      label: percent == null
          ? '$label: ancora nessun dato'
          : '$label $percent%',
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox.square(
            dimension: _size,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: (percent ?? 0) / 100),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (_, v, child) => CustomPaint(
                painter: RingPainter(
                  value: v,
                  stroke: 7,
                  color: p.accentText,
                  track: p.border,
                ),
                child: child,
              ),
              child: Center(
                child: Text(
                  percent == null ? '–' : '$percent%',
                  // Deve restare dentro l'anello.
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.3),
                  style: const TextStyle(
                    fontFamily: sportFont,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: p.textSecondary),
          ),
        ],
      ),
    );
  }
}
