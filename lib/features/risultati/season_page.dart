import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart' show ContentWidth;
import '../../shared/async_view.dart';
import '../../shared/member_photo.dart';
import '../../shared/ui.dart';
import '../carta/carta_page.dart' show openPlayerCard;
import '../carta/mini_card.dart';
import '../carte/special_cards_repository.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'match.dart';
import 'matches_repository.dart';
import 'result_ui.dart' show LinkTile, MatchFilters;
import 'season_table.dart';

/// Le classifiche della stagione con i filtri scelti nei Risultati. Si ricalcolano quando
/// cambiano partite, carte o rosa.
final seasonTableProvider = Provider.autoDispose
    .family<SeasonTable, (Team?, MatchKind?)>(
      (ref, filter) => SeasonTable(
        matches: ref.watch(matchesProvider).value ?? const <ClubMatch>[],
        cards: ref.watch(specialCardsProvider).value ?? const <SpecialCard>[],
        roster: ref.watch(rosaProvider).value ?? const <Member>[],
        now: ref.watch(clockProvider)(),
        team: filter.$1,
        kind: filter.$2,
      ),
    );

/// Apre "Stagione" con gli stessi filtri della pagina da cui si arriva.
void openSeason(BuildContext context, {Team? team, MatchKind? kind}) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => SeasonPage(team: team, kind: kind),
      ),
    );

/// I numeri della stagione: marcatori, porte inviolate e carte speciali del club. I primi tre
/// sul podio con la loro carta, poi fino al decimo e, più in basso, solo la propria riga:
/// nessuno finisce esposto in fondo.
class SeasonPage extends ConsumerStatefulWidget {
  const SeasonPage({super.key, this.team, this.kind});
  final Team? team;
  final MatchKind? kind;

  @override
  ConsumerState<SeasonPage> createState() => _SeasonPageState();
}

class _SeasonPageState extends ConsumerState<SeasonPage> {
  late Team? _team = widget.team;
  late MatchKind? _kind = widget.kind;
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final table = ref.watch(seasonTableProvider((_team, _kind)));
    final me = ref.watch(profileProvider).value?.id;
    final (rows, unit, empty, note) = switch (_tab) {
      0 => (
        table.goals,
        'gol',
        'Nessun gol in questa stagione.',
        'Contano i marcatori scritti in ogni partita.',
      ),
      1 => (
        table.cleanSheets,
        'porte inviolate',
        'Nessuna porta inviolata in questa stagione.',
        'Conta il portiere scritto in ogni partita: se non è lui, lo corregge '
            'il Direttivo.',
      ),
      _ => (
        table.specialCards,
        'carte',
        'Nessuna carta speciale in questa stagione.',
        'Le nero/oro della settimana e le blu elettrico.',
      ),
    };
    // Con meno di tre giocatori il podio sarebbe mezzo vuoto: basta l'elenco.
    final podium = rows.length >= 3;
    final first = podium ? 3 : 0;
    final shown = [
      ...rows.take(10).skip(first),
      ...rows.skip(10).where((r) => r.member.id == me),
    ];
    void open(SeasonRow r) => openPlayerCard(context, r.member.id);
    // Partite, carte e rosa servono tutte: finché ne manca una i conti sarebbero sbagliati.
    final sources = <AsyncValue<Object?>>[
      ref.watch(matchesProvider),
      ref.watch(specialCardsProvider),
      ref.watch(rosaProvider),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text('STAGIONE ${table.season}'),
        flexibleSpace: const Align(
          alignment: Alignment.topCenter,
          child: GoldRule(),
        ),
      ),
      body: ContentWidth(
        child: AsyncView(
          value: sources.firstWhere(
            (s) => !s.hasValue,
            orElse: () => sources.first,
          ),
          onRetry: () => ref
            ..invalidate(matchesProvider)
            ..invalidate(specialCardsProvider)
            ..invalidate(rosaProvider),
          data: (_) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              MatchFilters(
                team: _team,
                kind: _kind,
                onChanged: (team, kind) => setState(() {
                  _team = team;
                  _kind = kind;
                }),
              ),
              const SizedBox(height: 16),
              SegmentedTabs(
                labels: const ['Gol', 'Portieri', 'Carte'],
                selected: _tab,
                onSelected: (i) => setState(() => _tab = i),
              ),
              const SizedBox(height: 20),
              if (podium) ...[
                _Podium(rows: rows.take(3).toList(), unit: unit, onTap: open),
                const SizedBox(height: 20),
              ],
              if (rows.isEmpty)
                AppCard(
                  child: Text(
                    empty,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: p.textMuted),
                  ),
                )
              else if (shown.isNotEmpty)
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final (i, r) in shown.indexed) ...[
                        if (i > 0) const Divider(indent: 16, endIndent: 16),
                        _RankRow(
                          row: r,
                          unit: unit,
                          mine: r.member.id == me,
                          onTap: () => open(r),
                        ),
                      ],
                    ],
                  ),
                ),
              if (rows.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(note, style: TextStyle(fontSize: 14, color: p.textMuted)),
              ],
              const SizedBox(height: 20),
              LinkTile(
                icon: Icons.event_available_rounded,
                title: 'Presenze',
                subtitle: 'Degli ultimi 60 giorni',
                onTap: () {
                  // Questa pagina sta sopra le schede: prima si chiude.
                  final router = GoRouter.of(context);
                  Navigator.of(context).pop();
                  router.go('/presenze?scheda=statistiche');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// I primi tre con la loro carta: il primo al centro, più grande e più in alto.
class _Podium extends StatelessWidget {
  const _Podium({required this.rows, required this.unit, required this.onTap});
  final List<SeasonRow> rows;
  final String unit;
  final ValueChanged<SeasonRow> onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Tre carte da 112 e 92 punti con i margini: su un telefono stretto si riducono insieme.
      final fit = math.min(1.0, box.maxWidth / 332);
      Widget place(SeasonRow r, {bool first = false}) => Padding(
        padding: EdgeInsets.fromLTRB(6 * fit, first ? 0 : 18, 6 * fit, 0),
        child: SizedBox(
          width: (first ? 112 : 92) * fit,
          child: Semantics(
            container: true,
            button: true,
            label:
                '${r.rank}º posto, ${r.member.displayName}, ${r.value} $unit',
            excludeSemantics: true,
            onTap: () => onTap(r),
            child: Column(
              children: [
                MiniCard(member: r.member, onTap: () => onTap(r)),
                const SizedBox(height: 6),
                Text(
                  '${r.value}',
                  style: TextStyle(
                    fontFamily: sportFont,
                    fontSize: 22,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: context.pal.accentText,
                  ),
                ),
                Text(
                  '${r.rank}º',
                  style: TextStyle(fontSize: 14, color: context.pal.textMuted),
                ),
              ],
            ),
          ),
        ),
      );
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [place(rows[1]), place(rows[0], first: true), place(rows[2])],
      );
    },
  );
}

/// Una riga della classifica: posizione, volto, nome e numero. La propria sta in un riquadro
/// d'oro.
class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.row,
    required this.unit,
    required this.mine,
    required this.onTap,
  });
  final SeasonRow row;
  final String unit;
  final bool mine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final r = row;
    // Il riquadro sta un po' dentro la card, ma volti e numeri restano allineati agli altri.
    final inset = mine ? 4.0 : 0.0;
    return Semantics(
      container: true,
      button: true,
      label:
          '${r.rank}º posto, ${mine ? 'tu, ' : ''}${r.member.displayName}, '
          '${r.value} $unit, ${r.note}',
      excludeSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(inset),
        child: Material(
          color: mine ? p.accentTint : Colors.transparent,
          shape: mine
              ? RoundedRectangleBorder(
                  side: const BorderSide(color: MilanacColors.gold, width: 1.5),
                  borderRadius: BorderRadius.circular(14),
                )
              : null,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                12 - inset,
                8 - inset,
                16 - inset,
                8 - inset,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 34,
                    child: Text(
                      '${r.rank}º',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: sportFont,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: p.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  MemberAvatar(member: r.member, radius: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.member.displayName,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                        Text(
                          r.note,
                          style: TextStyle(fontSize: 14, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${r.value}',
                    style: TextStyle(
                      fontFamily: sportFont,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: p.accentText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
