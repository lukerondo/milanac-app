import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/ui.dart';
import '../calendario/club_break.dart';
import '../calendario/events_repository.dart';
import '../carta/mini_card.dart';
import '../presenze/attendance.dart';
import '../presenze/attendance_repository.dart';
import '../presenze/evening.dart';
import '../rosa/rosa_repository.dart';
import 'formation_repository.dart';
import 'formazione_page.dart' show formationPath;
import 'modules.dart';

/// La serata di oggi di una squadra, per la sua formazione: se si gioca e chi c'è.
class TeamTonight {
  const TeamTonight({
    required this.today,
    this.plays,
    this.pause,
    this.answers,
  });

  /// Oggi in Italia.
  final DateTime today;

  /// Stasera la squadra ha la serata; null finché calendario e pause non arrivano.
  final bool? plays;

  /// La pausa che la ferma stasera (null = nessuna).
  final ClubBreak? pause;

  /// Le risposte di stasera, per giocatore. null se non c'è la serata o se non sono ancora
  /// arrivate: allora di chi c'è non si dice niente.
  final Map<String, AttendanceEntry>? answers;

  /// Stasera risulta assente, anche solo perché non ha risposto entro le 18:30.
  bool isOut(String playerId) =>
      answers?[playerId]?.status == AttendanceStatus.assente;
}

final teamTonightProvider = Provider.autoDispose.family<TeamTonight, Team>((
  ref,
  team,
) {
  final today = italianDay(ref.watch(clockProvider)());
  final events = ref.watch(eventsProvider).value;
  final breaks = ref.watch(clubBreaksProvider);
  if (events == null || breaks == null) return TeamTonight(today: today);
  if (eveningEvent(events, today, breaks: breaks, teams: {team}) == null) {
    return TeamTonight(
      today: today,
      plays: false,
      pause: breakOn(breaks, today, {team}),
    );
  }
  final entries = ref.watch(attendanceProvider).value;
  return TeamTonight(
    today: today,
    plays: true,
    answers: entries == null
        ? null
        : {
            for (final e in entries)
              if (e.date == today) e.playerId: e,
          },
  );
});

/// La risposta a "gioco io?" per chi guarda.
class LineupNews {
  const LineupNews(
    this.title,
    this.detail, {
    this.starter = false,
    this.out = false,
  });
  final String title;
  final String detail;
  final bool starter;

  /// Stasera risulta assente.
  final bool out;

  /// [f] è la formazione pubblicata per stasera, [answer] la risposta di [me]. null se non
  /// lo riguarda: non è in campo e non è della squadra.
  static LineupNews? of(Formation f, Profile me, AttendanceEntry? answer) {
    final out = answer?.status == AttendanceStatus.assente;
    if (f.positionOf(me.id) case final position?) {
      final takes = f.takesInBrief(me.id);
      return LineupNews(
        'Sei titolare · $position',
        out
            ? 'Però risulti assente: se ci sei, avvisa il Direttivo.'
            : 'Modulo ${f.module}${takes == null ? '' : ' · batti $takes'}',
        starter: true,
        out: out,
      );
    }
    if (!me.teams.contains(f.team)) return null;
    if (out) {
      return LineupNews(
        'Stasera risulti assente',
        answer!.auto
            ? 'Non hai risposto entro le $attendanceDeadlineLabel. Se ci sei, '
                  'avvisa il Direttivo.'
            : 'Se cambi idea, avvisa il Direttivo.',
        out: true,
      );
    }
    return LineupNews(
      // Chi gioca in tutte e due le squadre può essere titolare nell'altra.
      me.teams.length > 1
          ? 'Non sei tra i titolari di ${f.team.label}'
          : 'Stasera non sei tra i titolari',
      'Tieniti pronto per tutta la serata.',
    );
  }
}

/// La striscia con la notizia: oro per chi è titolare, come le altre card per il resto.
class LineupStrip extends StatelessWidget {
  const LineupStrip({
    super.key,
    required this.leading,
    required this.title,
    required this.detail,
    this.gold = false,
    this.warning = false,
    this.onTap,
    this.action,
  });
  final Widget leading;

  /// Si mostra in maiuscolo.
  final String title;
  final String detail;
  final bool gold;

  /// Il dettaglio è un avviso: è titolare ma risulta assente.
  final bool warning;
  final VoidCallback? onTap;

  /// Un pulsante sotto il testo.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final card = AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      color: gold ? p.accentTint : null,
      borderColor: gold ? p.chipBorder : null,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              leading,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.toUpperCase(),
                      semanticsLabel: title,
                      style: TextStyle(
                        fontFamily: sportFont,
                        fontWeight: FontWeight.w600,
                        fontSize: gold ? 22 : 18,
                        height: 1.2,
                        letterSpacing: .4,
                        color: gold ? p.accentText : p.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: TextStyle(
                        fontSize: 15,
                        color: warning ? p.warning : p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(Icons.chevron_right_rounded, color: p.textSecondary),
            ],
          ),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
    return onTap == null
        ? card
        : MergeSemantics(child: Semantics(button: true, child: card));
  }
}

/// In cima alla sezione Formazione: "sei titolare" oppure, finché quella di stasera non
/// esce, che manca ancora (così una vecchia non sembra quella di stasera).
class FormationHeadline extends ConsumerWidget {
  const FormationHeadline({super.key, required this.formation, this.onPrepare});

  /// L'ultima formazione pubblicata della squadra mostrata.
  final Formation formation;

  /// Per il Direttivo: apre l'editor.
  final VoidCallback? onPrepare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tonight = ref.watch(teamTonightProvider(formation.team));
    final strip = tonight.plays == false
        ? _noEvening(tonight.pause)
        : formation.isPublishedOn(tonight.today)
        ? _mine(ref, tonight)
        // Senza calendario o pause non si sa ancora se stasera se ne aspetta una.
        : tonight.plays == null
        ? null
        : LineupStrip(
            leading: const IconTile(Icons.hourglass_empty_rounded),
            title: 'Quella di stasera non è ancora uscita',
            detail: 'Appena esce la trovi qui, nella Home e in Comunicazioni.',
            action: onPrepare == null
                ? null
                : FilledButton(
                    onPressed: onPrepare,
                    child: const Text('Prepara la formazione'),
                  ),
          );
    return strip == null
        ? const SizedBox.shrink()
        : Padding(padding: const EdgeInsets.only(bottom: 14), child: strip);
  }

  Widget _noEvening(ClubBreak? pause) => LineupStrip(
    leading: const IconTile(Icons.nightlight_round),
    title: 'Stasera non si gioca',
    detail: switch (pause) {
      null => 'Nessuna partita di ${formation.team.label} in calendario.',
      final b =>
        '${b.team?.label ?? 'Club'} in pausa'
            '${b.reason.isEmpty ? '' : ': ${b.reason}'}.',
    },
  );

  Widget? _mine(WidgetRef ref, TeamTonight tonight) {
    final me = ref.watch(profileProvider).value;
    if (me == null) return null;
    final news = LineupNews.of(formation, me, tonight.answers?[me.id]);
    if (news == null) return null;
    final member = ref
        .watch(rosaProvider)
        .value
        ?.where((m) => m.id == me.id)
        .firstOrNull;
    return LineupStrip(
      leading: news.starter && member != null
          ? SizedBox(width: 56, child: MiniCard(member: member, flies: false))
          : _newsIcon(news),
      title: news.title,
      detail: news.detail,
      gold: news.starter,
      warning: news.starter && news.out,
    );
  }
}

Widget _newsIcon(LineupNews news) => IconTile(
  news.starter
      ? Icons.sports_soccer_rounded
      : news.out
      ? Icons.event_busy_rounded
      : Icons.groups_rounded,
  solid: news.starter,
);

/// La stessa notizia nella Home, sopra la serata ([child]), dal momento in cui la
/// formazione di stasera è pubblicata. Chi non c'è lo legge già nella serata.
class HomeLineup extends ConsumerWidget {
  const HomeLineup({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider).value;
    final news = <(Team, LineupNews)>[];
    for (final team in Team.values) {
      if (me == null || !me.teams.contains(team)) continue;
      final tonight = ref.watch(teamTonightProvider(team));
      if (tonight.plays != true) continue;
      final f = ref.watch(formationProvider(team)).value;
      if (f == null || !f.isPublishedOn(tonight.today)) continue;
      final mine = LineupNews.of(f.publishedView, me, tonight.answers?[me.id]);
      if (mine != null && (mine.starter || !mine.out)) news.add((team, mine));
    }
    // Chi gioca in tutte e due le squadre ed è titolare in una: conta quella.
    if (news.any((n) => n.$2.starter)) news.removeWhere((n) => !n.$2.starter);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (team, mine) in news) ...[
          LineupStrip(
            leading: _newsIcon(mine),
            title: mine.title,
            detail: [
              if (mine.starter && me!.teams.length > 1) team.label,
              mine.detail,
            ].join(' · '),
            gold: mine.starter,
            warning: mine.out,
            onTap: () => context.go(formationPath(team)),
          ),
          const SizedBox(height: 12),
        ],
        child,
      ],
    );
  }
}
