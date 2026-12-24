import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'tournaments_repository.dart';

/// La classifica di un torneo, con la nostra riga in evidenza. Con tutte le colonne solo dove
/// c'è posto (tablet, PC): su un telefono taglierebbero i nomi delle squadre, quindi restano
/// nome e punti, con vittorie, pareggi, sconfitte e gol sotto il nome.
class StandingsTable extends StatelessWidget {
  const StandingsTable({super.key, required this.rows, this.onTap});

  /// Già in ordine, vedi [sortStandings].
  final List<StandingRow> rows;

  /// Il Direttivo tocca una squadra per modificarla (null = sola lettura).
  final ValueChanged<StandingRow>? onTap;

  static const _textSize = 15.0;

  /// Le colonne dopo il nome: titolo, larghezza, valore.
  static final _columns = <(String, double, String Function(StandingRow))>[
    ('G', 30, (r) => '${r.played}'),
    ('V', 30, (r) => '${r.won}'),
    ('N', 30, (r) => '${r.drawn}'),
    ('P', 30, (r) => '${r.lost}'),
    ('Gol', 46, (r) => '${r.goalsFor}:${r.goalsAgainst}'),
  ];
  static const _positionWidth = 26.0;
  static const _pointsWidth = 40.0;

  /// Quanto spazio devono avere i nomi perché ci stiano anche le altre colonne.
  static const _nameWidth = 180.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final p = context.pal;
      // Le colonne crescono con la grandezza del testo scelta sul telefono.
      final scale =
          MediaQuery.textScalerOf(context).scale(_textSize) / _textSize;
      final others = _columns.fold(0.0, (sum, c) => sum + c.$2);
      final full =
          constraints.maxWidth - 28 >=
          (_positionWidth + _nameWidth + others + _pointsWidth) * scale;
      Widget cell(String text, double width, [TextStyle? style]) => SizedBox(
        width: width * scale,
        child: Text(text, textAlign: TextAlign.center, style: style),
      );
      final head = TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: p.textMuted,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Chi usa il lettore dello schermo sente i nomi delle colonne in ogni riga.
          ExcludeSemantics(
            child: Container(
              color: p.surfaceHigh,
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
              child: Row(
                children: [
                  SizedBox(
                    width: _positionWidth * scale,
                    child: Text('#', style: head),
                  ),
                  Expanded(child: Text('Squadra', style: head)),
                  if (full)
                    for (final (title, width, _) in _columns)
                      cell(title, width, head),
                  cell('Pt', _pointsWidth, head),
                ],
              ),
            ),
          ),
          for (final (i, r) in rows.indexed)
            _row(context, i, r, scale: scale, full: full, cell: cell),
        ],
      );
    },
  );

  Widget _row(
    BuildContext context,
    int i,
    StandingRow r, {
    required double scale,
    required bool full,
    required Widget Function(String text, double width, [TextStyle? style])
    cell,
  }) {
    final p = context.pal;
    final tap = onTap == null ? null : () => onTap!(r);
    final ours = r.isUs ? p.accentText : null;
    final content = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.fromLTRB(16, 7, 12, 7),
      decoration: BoxDecoration(
        color: r.isUs ? p.accentTint : null,
        border: i == 0 ? null : Border(top: BorderSide(color: p.divider)),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          fontSize: _textSize,
          fontWeight: r.isUs ? FontWeight.w700 : FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: p.text,
        ),
        child: Row(
          children: [
            SizedBox(
              width: _positionWidth * scale,
              child: Text('${i + 1}', style: TextStyle(color: ours)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(r.teamName, style: TextStyle(color: ours)),
                  if (!full)
                    Text(
                      '${r.won}V ${r.drawn}N ${r.lost}P · '
                      'gol ${r.goalsFor}:${r.goalsAgainst}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: p.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            if (full)
              for (final (_, width, value) in _columns) cell(value(r), width),
            cell(
              '${r.points}',
              _pointsWidth,
              TextStyle(
                fontFamily: sportFont,
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: ours,
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: tap != null,
      onTap: tap,
      label:
          '${i + 1}ª ${r.teamName}, ${r.points} punti: ${r.won} vinte, '
          '${r.drawn} pari, ${r.lost} perse, gol ${r.goalsFor} a '
          '${r.goalsAgainst}',
      child: tap == null ? content : InkWell(onTap: tap, child: content),
    );
  }
}
