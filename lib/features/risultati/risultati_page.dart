import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/providers.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/async_view.dart';
import '../../shared/big_text.dart';
import '../../shared/faces.dart' show namesInBrief;
import '../../shared/ui.dart';
import 'match.dart';
import 'match_detail_page.dart';
import 'match_editor.dart';
import 'matches_repository.dart';
import 'opponent_crest.dart';
import 'result_ui.dart';
import 'season_page.dart';

/// Quante partite contano come "ultime": nella forma e in cima all'elenco.
const _latest = 5;

/// Risultati (scheda di Partite): filtri per squadra e tipo, bilancio con la forma e
/// l'elenco delle partite con l'esito V / N / P, come la tavola delle Partite.
class RisultatiPage extends ConsumerStatefulWidget {
  const RisultatiPage({super.key});

  @override
  ConsumerState<RisultatiPage> createState() => _RisultatiPageState();
}

class _RisultatiPageState extends ConsumerState<RisultatiPage> {
  /// Squadra (null = tutte) e tipo di partita (null = ufficiali e amichevoli).
  Team? _team;
  MatchKind? _kind;

  @override
  Widget build(BuildContext context) {
    final isDirettivo = ref.watch(profileProvider).value?.isDirettivo ?? false;
    final matches = ref.watch(matchesProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: isDirettivo
          ? LimitedText(
              child: FloatingActionButton.extended(
                onPressed: () => showMatchEditor(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Nuova partita'),
              ),
            )
          : null,
      body: AsyncView(
        value: matches,
        onRetry: () => ref.invalidate(matchesProvider),
        data: (all) {
          final list = all
              .where(
                (m) =>
                    (_kind == null || m.kind == _kind) &&
                    (_team == null || m.team == _team),
              )
              .toList();
          final record = MatchRecord(list);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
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
              if (record.played > 0) ...[
                _RecordCard(record: record, matches: list),
                const SizedBox(height: 20),
              ],
              const SectionLabel('Ultimi risultati'),
              const SizedBox(height: 10),
              if (list.isEmpty)
                AppCard(
                  child: Text(
                    'Nessuna partita registrata.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: context.pal.textMuted,
                    ),
                  ),
                )
              else ...[
                MatchList(matches: list.take(_latest).toList()),
                // Dopo le ultime partite, che sono quello che si cerca, ma prima di
                // tutte le altre: in fondo all'elenco non la troverebbe nessuno.
                const SizedBox(height: 12),
                _SeasonTile(team: _team, kind: _kind),
                if (list.length > _latest) ...[
                  const SizedBox(height: 20),
                  const SectionLabel('Partite precedenti'),
                  const SizedBox(height: 10),
                  MatchList(matches: list.skip(_latest).toList()),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Bilancio delle partite mostrate (giocate, vinte, pari, perse e gol) e la forma: le ultime
/// cinque, con l'esito sopra lo scudetto dell'avversario.
class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.record, required this.matches});
  final MatchRecord record;
  final List<ClubMatch> matches;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final cells = [
      ('${record.played}', 'Giocate', p.text),
      ('${record.wins}', 'Vinte', p.success),
      ('${record.draws}', 'Pari', p.textSecondary),
      ('${record.losses}', 'Perse', p.danger),
      ('${record.goalsFor}:${record.goalsAgainst}', 'Gol', p.accentText),
    ];
    final played = [
      for (final m in matches)
        if (m.outcome != MatchOutcome.daGiocare) m,
    ]..sort(newestMatchFirst);
    // Dalla meno recente: l'ultima giocata è a destra.
    final last = played.take(_latest).toList().reversed.toList();
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                for (final (value, label, color) in cells)
                  Expanded(
                    child: Column(
                      children: [
                        FittedBox(
                          child: Text(
                            value,
                            style: TextStyle(
                              fontFamily: sportFont,
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: color,
                            ),
                          ),
                        ),
                        FittedBox(
                          child: Text(
                            label,
                            style: TextStyle(fontSize: 13, color: p.textMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: _RecordBar(record: record),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SectionLabel(
              last.length == 1
                  ? 'Ultima partita'
                  : 'Ultime ${last.length} partite',
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (var i = 0; i < _latest; i++)
                  Expanded(
                    child: i < last.length
                        ? _FormCell(
                            match: last[i],
                            latest: i == last.length - 1,
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Vinte, pareggiate e perse in proporzione. I numeri sono già scritti sopra.
class _RecordBar extends StatelessWidget {
  const _RecordBar({required this.record});
  final MatchRecord record;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final parts = [
      (record.wins, p.success),
      (record.draws, p.textMuted),
      (record.losses, p.danger),
    ].where((part) => part.$1 > 0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        height: 10,
        child: Row(
          spacing: 2,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (n, color) in parts)
              Expanded(
                flex: n,
                child: ColoredBox(color: color),
              ),
          ],
        ),
      ),
    );
  }
}

/// Una delle ultime partite: esito e scudetto dell'avversario. L'ultima è cerchiata d'oro.
class _FormCell extends StatelessWidget {
  const _FormCell({required this.match, required this.latest});
  final ClubMatch match;
  final bool latest;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final m = match;
    final (fg, bg) = outcomeColors(p, m.outcome);
    void open() => openMatch(context, m.id);
    return Semantics(
      container: true,
      button: true,
      label:
          '${latest ? 'Ultima: ' : ''}${outcomeLabel(m.outcome)} '
          '${m.goalsFor} a ${m.goalsAgainst} contro ${m.opponent}',
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            children: [
              Container(
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(8),
                  border: latest
                      ? Border.all(color: MilanacColors.gold, width: 2)
                      : null,
                ),
                child: Text(
                  outcomeLetter(m.outcome),
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.4),
                  style: TextStyle(
                    fontFamily: sportFont,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    height: 1,
                    color: fg,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              OpponentCrest(m.opponent, size: 26),
            ],
          ),
        ),
      ),
    );
  }
}

/// Porta alle classifiche della stagione; sotto il titolo, chi guida i marcatori.
class _SeasonTile extends ConsumerWidget {
  const _SeasonTile({required this.team, required this.kind});
  final Team? team;
  final MatchKind? kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(seasonTableProvider((team, kind))).goals;
    final leaders = [
      for (final r in goals)
        if (r.rank == 1) r.member,
    ];
    return LinkTile(
      icon: Icons.leaderboard_rounded,
      title: 'I numeri della stagione',
      subtitle: leaders.isEmpty
          ? 'Gol, porte inviolate e carte speciali'
          : '${leaders.length == 1 ? 'Capocannoniere' : 'Capocannonieri'}: '
                '${namesInBrief(leaders)}, ${goals.first.value} gol',
      onTap: () => openSeason(context, team: team, kind: kind),
    );
  }
}

/// Apre il dettaglio di una partita sopra le schede.
void openMatch(BuildContext context, String matchId) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute(builder: (_) => MatchDetailPage(matchId: matchId)));

/// Le partite in una card, una riga ciascuna, separate da un filetto.
class MatchList extends StatelessWidget {
  const MatchList({super.key, required this.matches});
  final List<ClubMatch> matches;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (i, m) in matches.indexed) ...[
          if (i > 0) const Divider(indent: 16, endIndent: 16),
          MatchRow(match: m),
        ],
      ],
    ),
  );
}

/// Riga di una partita: esito, avversario, competizione, punteggio e data.
class MatchRow extends ConsumerWidget {
  const MatchRow({super.key, required this.match});
  final ClubMatch match;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    // Solo il numero: la riga non si ridisegna per i media delle altre partite.
    final mediaCount = ref.watch(
      matchMediaProvider(match.id).select((m) => m.value?.length ?? 0),
    );
    return InkWell(
      onTap: () => openMatch(context, match.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            // Lo scudetto dell'avversario con l'esito nell'angolo.
            SizedBox(
              width: 46,
              height: 46,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  OpponentCrest(match.opponent, size: 44),
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: OutcomeBadge(match.outcome, size: 20),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    match.opponent,
                    maxLines: hasBigText(context) ? 4 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    matchSubtitle(match),
                    maxLines: hasBigText(context) ? 4 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: p.textMuted),
                  ),
                ],
              ),
            ),
            if (mediaCount > 0) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: mediaCount == 1
                    ? 'Un video o una foto'
                    : '$mediaCount video e foto',
                child: Icon(
                  Icons.play_circle_rounded,
                  size: 20,
                  color: p.accentText,
                ),
              ),
            ],
            const SizedBox(width: 12),
            // Ingrandito meno del resto: il nome dell'avversario ha bisogno di spazio.
            LimitedText(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    scoreText(match),
                    style: const TextStyle(
                      fontFamily: sportFont,
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      letterSpacing: .6,
                      height: 1.15,
                    ),
                  ),
                  Text(
                    DateFormat('d MMM', 'it').format(match.playedAt),
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
