import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart' show ContentWidth;
import '../../shared/async_view.dart';
import '../../shared/stage.dart';
import '../../shared/ui.dart';
import '../carta/card_colors.dart';
import '../risultati/match.dart';
import '../risultati/matches_repository.dart';
import '../risultati/result_ui.dart';
import '../risultati/risultati_page.dart' show openMatch;
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'card_showcase.dart';
import 'card_stage.dart';
import 'special_cards_repository.dart';

/// Le Carte speciali a tutto schermo, sopra la pagina aperta (dalla partita o dal
/// profilo): indietro si torna lì.
void openSpecialCards(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (_) =>
            const Scaffold(appBar: _FullScreenBar(), body: CarteSpecialiPage()),
      ),
    );

class _FullScreenBar extends StatelessWidget implements PreferredSizeWidget {
  const _FullScreenBar();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    title: const Text('CARTE SPECIALI'),
    flexibleSpace: const Align(
      alignment: Alignment.topCenter,
      child: GoldRule(),
    ),
  );
}

/// Sezione "Carte speciali": quelle della settimana sul palco, da scorrere di lato, e
/// sotto la bacheca con le vecchie, un ripiano per giornata.
class CarteSpecialiPage extends ConsumerWidget {
  const CarteSpecialiPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(specialCardsProvider);
    final members = {
      for (final m in ref.watch(rosaProvider).value ?? const <Member>[])
        m.id: m,
    };
    final matches = {
      for (final m in ref.watch(matchesProvider).value ?? const <ClubMatch>[])
        m.id: m,
    };
    // Si ridisegna anche quando una carta scade (le carte valide si ricalcolano da sé).
    ref.watch(activeSpecialCardsProvider);
    final isDirettivo = ref.watch(profileProvider).value?.isDirettivo ?? false;
    final now = ref.watch(clockProvider)();
    final p = context.pal;
    return AsyncView(
      value: cards,
      onRetry: () => ref.invalidate(specialCardsProvider),
      data: (all) {
        final active = stageOrder(all.where((c) => c.activeAt(now)));
        final past = all.where((c) => !c.activeAt(now)).toList()
          ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
        // La bacheca è per partita, dalla più recente.
        final groups = <String?, List<SpecialCard>>{};
        for (final c in past) {
          groups.putIfAbsent(c.matchId, () => []).add(c);
        }
        final shelves = groups.entries.toList();
        final lastPlayed = _lastPlayed(matches.values);
        return LayoutBuilder(
          builder: (context, box) {
            // Il palco va da un bordo all'altro, il resto sta in una colonna leggibile.
            final side = math.max(
              16.0,
              (box.maxWidth - ContentWidth.maxWidth) / 2 + 16,
            );
            Widget column(Widget child, {double top = 0}) => Padding(
              padding: EdgeInsets.fromLTRB(side, top, side, 0),
              child: child,
            );
            return ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _StageBand(
                  child: active.isEmpty
                      ? EmptyCardsStage(
                          onAssign: isDirettivo && lastPlayed != null
                              ? () => openMatch(context, lastPlayed.id)
                              : null,
                        )
                      : SpecialCardsStage(
                          cards: active,
                          members: members,
                          title: _weekTitle(active, matches),
                          lines: _weekLines(active, matches, now),
                        ),
                ),
                column(const SectionLabel('Storico'), top: 22),
                if (shelves.isEmpty)
                  column(
                    Text(
                      'Qui resteranno in bacheca le carte delle settimane passate.',
                      style: TextStyle(fontSize: 15, color: p.textMuted),
                    ),
                    top: 6,
                  )
                else
                  const SizedBox(height: 10),
                for (final (i, MapEntry(key: id, value: list))
                    in shelves.indexed)
                  column(
                    ShowcaseShelf(
                      title: _dayTitle(matches[id], list.first),
                      cards: list..sort(compareCardsForDisplay),
                      members: members,
                      first: i == 0,
                      last: i == shelves.length - 1,
                      onOpen: (c) => _openPast(
                        context,
                        title: _dayTitle(matches[id], c),
                        cards: list,
                        members: members,
                        from: c,
                      ),
                    ),
                  ),
                column(
                  Text(
                    'Le nero/oro le sceglie il Direttivo dopo ogni giornata, una per '
                    'reparto. La blu elettrico arriva da sola: tripletta o tre partite '
                    'di fila senza subire gol. Durano 7 giorni.',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      color: p.textMuted,
                    ),
                  ),
                  top: 18,
                ),
              ],
            );
          },
        );
      },
    );
  }

  static ClubMatch? _lastPlayed(Iterable<ClubMatch> matches) {
    ClubMatch? last;
    for (final m in matches) {
      if (m.outcome == MatchOutcome.daGiocare) continue;
      if (last == null || m.playedAt.isAfter(last.playedAt)) last = m;
    }
    return last;
  }

  /// "Questa settimana · 2ª giornata" (la giornata solo se la partita è una).
  static String _weekTitle(
    List<SpecialCard> cards,
    Map<String, ClubMatch> matches,
  ) {
    final played = {for (final c in cards) c.matchId};
    final match = played.length == 1 ? matches[played.single] : null;
    return [
      'Questa settimana',
      if (match != null) ?matchdayOf(match),
    ].join(' · ');
  }

  /// Le partite della settimana, ognuna con la scadenza delle sue carte.
  static List<String> _weekLines(
    List<SpecialCard> cards,
    Map<String, ClubMatch> matches,
    DateTime now,
  ) {
    final ends = <String?, DateTime>{};
    for (final c in cards) {
      final end = ends[c.matchId];
      if (end == null || c.endsAt.isBefore(end)) ends[c.matchId] = c.endsAt;
    }
    return [
      for (final MapEntry(key: id, value: end) in ends.entries)
        [
          if (matches[id] case final match?) matchTitle(match),
          'scadono ${relativeDay(end, now)}',
        ].join(' · '),
    ];
  }

  /// "1ª giornata · Sporting Joypad 0 – 1", o la data se la partita non c'è più.
  static String _dayTitle(ClubMatch? m, SpecialCard card) => m == null
      ? DateFormat('d MMMM yyyy', 'it').format(card.startsAt)
      : [
          matchdayOf(m) ?? DateFormat('d MMMM', 'it').format(m.playedAt),
          '${m.opponent} ${scoreText(m)}',
        ].join(' · ');
}

/// Le carte di una giornata passata di nuovo sul palco, a tutto schermo.
void _openPast(
  BuildContext context, {
  required String title,
  required List<SpecialCard> cards,
  required Map<String, Member> members,
  required SpecialCard from,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      backgroundColor: MilanacColors.black,
      appBar: const _FullScreenBar(),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const StageBackdrop(),
          SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: SpecialCardsStage(
              cards: stageOrder(cards),
              members: members,
              title: title,
              initial: from.id,
            ),
          ),
        ],
      ),
    ),
  ),
);

/// La fascia del palco in cima alla pagina, con lo stadio dietro.
class _StageBand extends StatelessWidget {
  const _StageBand({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      children: [
        const Positioned.fill(child: StageBackdrop()),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: child,
        ),
        const Positioned(left: 0, right: 0, bottom: 0, child: GoldFadeLine()),
      ],
    ),
  );
}

/// Riga compatta di una carta: tipo, reparto, giocatore, motivo e bonus.
class SpecialCardRow extends StatelessWidget {
  const SpecialCardRow({super.key, required this.card, required this.member});
  final SpecialCard card;
  final Member? member;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final ink = CardColors.ink(p, isBlue: card.isBlue);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(card.kind.icon, color: ink, size: 20),
          const SizedBox(width: 8),
          SizedBox(
            width: 40,
            child: Text(
              card.reparto,
              style: TextStyle(
                fontFamily: sportFont,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  member?.displayName ?? 'Ex membro',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (card.reason != null)
                  Text(
                    card.reason!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: p.textMuted),
                  ),
              ],
            ),
          ),
          Text(
            '+${card.bonus}',
            style: TextStyle(
              fontFamily: sportFont,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// "MILANAC 3 – 1 Dinamo Pixel": il club prima, con i suoi gol prima.
String matchTitle(ClubMatch m) {
  final us = m.team.label;
  if (m.outcome == MatchOutcome.daGiocare) return '$us – ${m.opponent}';
  return '$us ${scoreText(m)} ${m.opponent}';
}
