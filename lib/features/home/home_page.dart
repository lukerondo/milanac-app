import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/async_view.dart';
import '../../shared/big_text.dart';
import '../../shared/column_sides.dart';
import '../../shared/shared_links.dart';
import '../../shared/ui.dart';
import '../../shared/update_card.dart';
import '../calendario/club_break.dart';
import '../calendario/club_event.dart';
import '../calendario/events_repository.dart';
import '../carte/special_cards_repository.dart';
import '../carte/week_strip.dart';
import '../formazione/formazione_page.dart' show formationPath;
import '../formazione/lineup_news.dart' show HomeLineup;
import '../news/news_item.dart';
import '../news/news_page.dart';
import '../news/news_repository.dart';
import '../presenze/attendance.dart';
import '../presenze/attendance_repository.dart';
import '../presenze/attendance_ui.dart' show statusIcon;
import '../presenze/evening.dart';
import '../presenze/my_answer.dart';
import '../presenze/squad_count.dart';
import '../risultati/match.dart';
import '../risultati/match_detail_page.dart';
import '../risultati/matches_repository.dart';
import '../risultati/opponent_crest.dart';
import '../risultati/result_ui.dart' show ClubCrest;
import '../risultati/versus.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'closing_pill.dart';
import 'home_hero.dart';
import 'match_day.dart';
import 'rest_day_answer.dart';

/// La Home: lo stadio con il saluto e la tua carta, la serata di oggi, poi la prossima
/// partita, l'ultimo risultato e Mondo Proclub.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    clipBehavior: ColumnSides.clipOf(context),
    padding: const EdgeInsets.only(bottom: 32),
    // Ogni card è un elemento dell'elenco: una colonna sola con tutte dentro manda in
    // errore il lettore di schermo quando esce per metà dalla vista (Flutter 3.47).
    children: const [
      // Lo stadio arriva ai bordi; la card della serata sta sul prato. La versione nuova viene
      // prima: chi ha l'APK del link non ha altro modo di saperlo, e più in basso non si vede.
      HomeHero(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UpdateCard(padding: EdgeInsets.only(bottom: 12)),
            HomeLineup(child: TonightCard()),
          ],
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: NextMatchCard(),
      ),
      WeekStrip(),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: LastResultCard(),
      ),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: MondoPanel(),
      ),
    ],
  );
}

/// Titolo di una card (Oswald 18-24, maiuscolo).
TextStyle _cardTitle(AppPalette p, {double size = 20}) => TextStyle(
  fontFamily: sportFont,
  fontWeight: FontWeight.w600,
  fontSize: size,
  letterSpacing: size * .02,
  color: p.text,
);

// ------------------------------------------------------------------ stasera

/// La serata di oggi per la squadra del membro: la sua risposta e i conteggi.
class TonightCard extends ConsumerWidget {
  const TonightCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final me = ref.watch(profileProvider).value;
    final events = ref.watch(eventsProvider).value ?? const <ClubEvent>[];
    final breaks = ref.watch(clubBreaksProvider) ?? const <ClubBreak>[];
    final attendance = ref.watch(attendanceProvider);
    final rosa = ref.watch(rosaProvider);
    final now = ref.watch(clockProvider)();
    // Stasera in Italia, come sul server (anche la scadenza delle 18:30).
    final today = italianDay(now);
    final myTeams = me?.teams ?? const {Team.milanac};
    final event = eveningEvent(events, today, breaks: breaks, teams: myTeams);
    // Sabato e domenica senza eventi, o club in pausa: niente serata.
    if (event == null) {
      return _NoEvening(
        team: mainTeam(myTeams),
        next: nextEvening(events, today, breaks: breaks, teams: myTeams),
        pause: breakOn(breaks, today, myTeams),
      );
    }
    final team =
        event.team ?? teamOn(events, today, breaks: breaks, teams: myTeams);
    // Giorno di partita: la card diventa il Match Day.
    final matchDay = event.type.isMatch && event.id.isNotEmpty;
    final answered = attendance.value?.any(
      (e) => e.playerId == me?.id && e.date == today,
    );

    void retry() {
      ref.invalidate(rosaProvider);
      ref.invalidate(attendanceProvider);
    }

    return AppCard(
      important: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Sui telefoni stretti "Chiude tra 1 h 30" va sotto, non stringe il titolo.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              SectionLabel(
                '${matchDay ? 'Match day' : 'Stasera'} · ${team.label}',
                gold: true,
              ),
              if (answered == false) ClosingPill(day: today),
            ],
          ),
          const SizedBox(height: 2),
          if (matchDay) ...[
            const SizedBox(height: 10),
            MatchDayHeader(event: event, team: team),
            const SizedBox(height: 14),
          ] else ...[
            Text(
              '${event.type.label.toUpperCase()} '
              '${DateFormat('HH:mm').format(event.startsAt)}',
              style: _cardTitle(p, size: 24),
            ),
            if (event.title != event.type.label)
              Text(
                event.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.textSecondary, fontSize: 15),
              ),
          ],
          AsyncView(
            value: rosa,
            onRetry: retry,
            data: (all) => AsyncView(
              value: attendance,
              onRetry: retry,
              data: (entries) {
                final members = [
                  for (final m in all)
                    if (m.active &&
                        m.role != ClubRole.pending &&
                        m.teams.contains(team))
                      m,
                ]..sort((a, b) => a.displayName.compareTo(b.displayName));
                final tonight = {
                  for (final e in entries.where((e) => e.date == today))
                    e.playerId: e,
                };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Tonight(
                      me: me,
                      team: team,
                      members: members,
                      tonight: tonight,
                      today: today,
                      now: now,
                      event: event,
                      matchDay: matchDay,
                    ),
                    if (matchDay)
                      MatchDayExtras(
                        event: event,
                        team: team,
                        ready: [
                          for (final m in members)
                            if (tonight[m.id]?.status
                                case AttendanceStatus.presente ||
                                    AttendanceStatus.ritardo)
                              m,
                        ],
                        absent:
                            tonight[me?.id]?.status == AttendanceStatus.assente,
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Sabato o domenica senza eventi: la serata non c'è (le serate del club sono dal lunedì
/// al venerdì) e si vede la prossima, dove si può già rispondere.
class _NoEvening extends StatelessWidget {
  const _NoEvening({required this.team, required this.next, this.pause});
  final Team team;
  final ({DateTime day, ClubEvent event}) next;

  /// La pausa del club che ferma stasera (null = fine settimana senza eventi).
  final ClubBreak? pause;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final day = DateFormat('EEEE d MMMM', 'it').format(next.day);
    final event = next.event;
    return AppCard(
      important: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel('Stasera · ${team.label}', gold: true),
          const SizedBox(height: 2),
          Text(
            pause == null ? 'RIPOSO' : 'CLUB IN PAUSA',
            style: _cardTitle(p, size: 24),
          ),
          Text(switch (pause) {
            null =>
              'Le serate del club sono dal lunedì al venerdì, $eveningHours. '
                  'Nel fine settimana si gioca solo con un evento in calendario.',
            final b => [
              if (b.reason.isNotEmpty) '${b.reason}.',
              'Niente allenamento e nessuna presenza da segnare.',
            ].join(' '),
          }, style: TextStyle(color: p.textSecondary, fontSize: 15)),
          const SizedBox(height: 14),
          Divider(color: p.border, height: 1),
          Semantics(
            container: true,
            button: true,
            label: 'Apri la prossima serata',
            child: InkWell(
              onTap: () => context.go('/presenze?giorno=${dateKey(next.day)}'),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${pause == null ? 'Prossima serata' : 'Si riprende'}: '
                          '${day[0].toUpperCase()}'
                          '${day.substring(1)} · ${event.type.label} '
                          '${DateFormat('HH:mm').format(event.startsAt)}',
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: p.textSecondary),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Alla partita si risponde dalla sua locandina, qui sotto.
          if (pause == null && !event.type.isMatch)
            RestDayAnswer(day: next.day),
        ],
      ),
    );
  }
}

/// La propria risposta per stasera e i conteggi della squadra.
class _Tonight extends StatelessWidget {
  const _Tonight({
    required this.me,
    required this.team,
    required this.members,
    required this.tonight,
    required this.today,
    required this.now,
    required this.event,
    required this.matchDay,
  });
  final Profile? me;
  final Team team;
  final List<Member> members;
  final Map<String, AttendanceEntry> tonight;
  final DateTime today;
  final DateTime now;
  final ClubEvent event;
  final bool matchDay;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final me = this.me;
    final mine = me == null ? null : tonight[me.id];
    final isMember = me != null && members.any((m) => m.id == me.id);
    final open = answersOpen(today, now);

    final status = !isMember
        ? null
        : mine != null
        ? 'La tua risposta: ${describeAttendance(mine)}'
              '${open ? ' · modificabile fino alle $attendanceDeadlineLabel' : ''}'
        : open
        ? 'Ci sei? Rispondi entro le $attendanceDeadlineLabel.'
        : 'Risposte chiuse alle $attendanceDeadlineLabel: chi non ha risposto risulta assente.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (status != null)
          Text(status, style: TextStyle(color: p.textSecondary, fontSize: 15)),
        if (isMember) ...[
          const SizedBox(height: 14),
          MyAnswer(
            playerId: me.id,
            day: today,
            now: now,
            event: event,
            mine: mine,
          ),
        ],
        const SizedBox(height: 14),
        Divider(color: p.border, height: 1),
        Semantics(
          container: true,
          button: true,
          label: 'Apri le presenze',
          child: InkWell(
            onTap: () => context.go('/presenze'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: SquadCount(
                      team: team,
                      day: today,
                      now: now,
                      members: members,
                      answers: tonight,
                      myId: me?.id,
                      small: true,
                      faces: !matchDay,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, color: p.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ partite

/// La prossima partita (ufficiale o amichevole) delle squadre del membro.
class NextMatchCard extends ConsumerWidget {
  const NextMatchCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider).value;
    // Gli orari degli eventi sono in ora italiana.
    final now = italianClock(ref.watch(clockProvider)());
    final myTeams = me?.teams ?? const {Team.milanac};
    final events = ref.watch(eventsProvider).value ?? const <ClubEvent>[];
    // La partita di stasera è già nel Match Day, in cima.
    final tonight = eveningEvent(
      events,
      DateTime(now.year, now.month, now.day),
      breaks: ref.watch(clubBreaksProvider) ?? const [],
      teams: myTeams,
    );
    final next =
        events
            .where(
              (e) =>
                  e.type.isMatch &&
                  e.id != tonight?.id &&
                  e.concerns(myTeams) &&
                  e.startsAt.isAfter(now.subtract(const Duration(hours: 3))),
            )
            .toList()
          ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final event = next.firstOrNull;
    if (event == null) return const SizedBox.shrink();
    final team = event.team ?? mainTeam(myTeams);
    final headline = matchHeadline(event, team);
    final when = DateFormat("EEEE d MMMM, HH:mm", 'it').format(event.startsAt);
    // "FVPA – 3ª giornata": la competizione va nell'etichetta, la giornata sotto.
    final parts = headline.detail?.split(RegExp(r'\s+[–-]\s+'));
    final competition = parts != null && parts.length > 1 ? parts.first : null;
    final round = parts == null
        ? null
        : parts.length > 1
        ? parts.skip(1).join(' – ')
        : parts.first == event.type.label
        ? null
        : parts.first;
    final kind =
        competition ??
        (event.type == EventType.torneo ? 'Torneo' : 'Amichevole');
    final opponent = headline.opponent;
    final day = dayOnly(event.startsAt);
    final answer = ref.watch(
      attendanceProvider.select(
        (entries) => entries.value
            ?.where((e) => e.playerId == me?.id && e.date == day)
            .firstOrNull,
      ),
    );
    // Per oggi si risponde già qui sopra; per una partita troppo lontana non ancora.
    final canTell =
        me != null &&
        day != dayOnly(now) &&
        canAnswer(day, ref.watch(clockProvider)());
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: _PosterCard(
        opponent: opponent ?? headline.title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'PROSSIMA PARTITA · ${kind.toUpperCase()}',
                    style: posterLabel,
                  ),
                ),
                const SizedBox(width: 8),
                // Quanto manca, a colpo d'occhio.
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: MilanacColors.gold,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    countdownLabel(now, event.startsAt),
                    style: const TextStyle(
                      color: MilanacColors.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (opponent == null)
              Row(
                children: [
                  const ClubCrest(size: 60),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      headline.title.toUpperCase(),
                      style: posterName,
                    ),
                  ),
                ],
              )
            else
              Fixture(
                home: FixtureSide(team.label, const ClubCrest(size: 66)),
                away: FixtureSide(opponent, OpponentCrest(opponent, size: 66)),
                middle: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'VS',
                      style: TextStyle(
                        fontFamily: sportFont,
                        fontWeight: FontWeight.w700,
                        fontSize: 30,
                        height: 1.1,
                        color: HeroText.accent,
                      ),
                    ),
                    Text(
                      DateFormat('HH:mm').format(event.startsAt),
                      style: posterName.copyWith(fontSize: 18),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Text(
              [?round, when].join(' · '),
              textAlign: opponent == null ? TextAlign.start : TextAlign.center,
              style: const TextStyle(color: HeroText.secondary, fontSize: 15),
            ),
            const SizedBox(height: 12),
            if (canTell) ...[
              FilledButton.icon(
                style: answer == null ? _posterGold : _posterAnswer,
                onPressed: () => context.go('/presenze?giorno=${dateKey(day)}'),
                icon: Icon(
                  answer == null
                      ? Icons.how_to_reg_rounded
                      : statusIcon(answer.status),
                ),
                label: Text(
                  answer == null
                      ? 'Ci sei?'
                      : 'La tua risposta: ${answer.status.label}',
                ),
              ),
              const SizedBox(height: 8),
            ],
            FieldRow(
              fields: [
                OutlinedButton(
                  style: _posterButton,
                  // La formazione della squadra che gioca la partita.
                  onPressed: () => context.go(formationPath(team)),
                  child: const Text('Formazione'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    foregroundColor: HeroText.accent,
                    textStyle: const TextStyle(
                      fontFamily: bodyFont,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: () => context.go('/partite?scheda=calendario'),
                  child: const Text('Calendario'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Ci sei?": l'invito in oro; dopo la risposta resta la scelta, più discreta.
final _posterGold = FilledButton.styleFrom(
  minimumSize: const Size(0, 48),
  foregroundColor: MilanacColors.ink,
  backgroundColor: MilanacColors.gold,
);
final _posterAnswer = FilledButton.styleFrom(
  minimumSize: const Size(0, 48),
  foregroundColor: HeroText.primary,
  backgroundColor: MilanacColors.ivory.withValues(alpha: .14),
);

final _posterButton = OutlinedButton.styleFrom(
  minimumSize: const Size(0, 44),
  // Stretti ai lati: su un telefono piccolo la parola deve starci intera.
  padding: const EdgeInsets.symmetric(horizontal: 6),
  foregroundColor: HeroText.primary,
  backgroundColor: MilanacColors.black.withValues(alpha: .35),
  side: BorderSide(color: MilanacColors.ivory.withValues(alpha: .55)),
  textStyle: const TextStyle(
    fontFamily: bodyFont,
    fontSize: 15,
    fontWeight: FontWeight.w700,
  ),
);

/// Una partita come locandina: il fondo della sfida (rossonero contro i colori
/// dell'avversario) e il contenuto sopra.
class _PosterCard extends StatelessWidget {
  const _PosterCard({
    required this.opponent,
    required this.child,
    this.usFirst = true,
    this.onTap,
  });
  final String opponent;
  final bool usFirst;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => AppCard(
    hero: true,
    padding: EdgeInsets.zero,
    onTap: onTap,
    child: Stack(
      children: [
        Positioned.fill(
          child: VersusBackdrop(opponent: opponent, usFirst: usFirst),
        ),
        Padding(padding: const EdgeInsets.all(16), child: child),
      ],
    ),
  );
}

/// L'ultimo risultato delle squadre del membro, in evidenza: punteggio, marcatori e
/// carte speciali assegnate.
class LastResultCard extends ConsumerWidget {
  const LastResultCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider).value;
    final myTeams = me?.teams ?? const {Team.milanac};
    final played =
        (ref.watch(matchesProvider).value ?? const <ClubMatch>[])
            .where(
              (m) =>
                  myTeams.contains(m.team) &&
                  m.outcome != MatchOutcome.daGiocare,
            )
            .toList()
          // Con due partite nella stessa sera vale l'ultima inserita.
          ..sort(newestMatchFirst);
    final m = played.firstOrNull;
    if (m == null) return const SizedBox.shrink();
    final cards = (ref.watch(specialCardsProvider).value ?? const [])
        .where((c) => c.matchId == m.id)
        .length;
    // La card "hero" è scura anche nel tema chiaro: i colori degli esiti sono quelli
    // del tema scuro.
    const dark = AppPalette.dark;
    final (label, fg, bg) = switch (m.outcome) {
      MatchOutcome.vittoria => ('Vittoria', dark.success, dark.successBg),
      MatchOutcome.pareggio => ('Pareggio', dark.textSecondary, dark.border),
      _ => ('Sconfitta', dark.danger, dark.dangerBg),
    };
    final round = m.competition == null
        ? m.kind.label
        : m.competition!.split('–').last.trim();
    final us = FixtureSide(m.team.label, const ClubCrest(size: 58));
    final them = FixtureSide(m.opponent, OpponentCrest(m.opponent, size: 58));
    final (home, away) = m.home ? (us, them) : (them, us);
    final score = m.home
        ? '${m.goalsFor} – ${m.goalsAgainst}'
        : '${m.goalsAgainst} – ${m.goalsFor}';
    final details = [
      if ((m.scorers ?? '').trim().isNotEmpty) 'Gol: ${m.scorers!.trim()}',
      if (cards == 1) '1 carta speciale assegnata',
      if (cards > 1) '$cards carte speciali assegnate',
    ];
    void open() => Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => MatchDetailPage(matchId: m.id)),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Semantics(
        button: true,
        label: [
          'Ultimo risultato, $round: ${m.team.label} ${m.goalsFor}, '
              '${m.opponent} ${m.goalsAgainst}',
          label,
          ...details,
        ].join('. '),
        excludeSemantics: true,
        onTap: open,
        child: _PosterCard(
          opponent: m.opponent,
          usFirst: m.home,
          onTap: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'ULTIMO RISULTATO · ${round.toUpperCase()}',
                      maxLines: hasBigText(context) ? 4 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: posterLabel,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Fixture(
                home: home,
                away: away,
                // Già grande di suo: ingrandito toglierebbe spazio ai nomi.
                middle: LimitedText(
                  child: Text(
                    score,
                    style: const TextStyle(
                      fontFamily: sportFont,
                      fontWeight: FontWeight.w700,
                      fontSize: 42,
                      height: 1.1,
                      letterSpacing: 2,
                      color: HeroText.accent,
                    ),
                  ),
                ),
              ),
              if (details.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  details.join(' · '),
                  textAlign: TextAlign.center,
                  maxLines: hasBigText(context) ? 5 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: HeroText.secondary,
                    fontSize: 15,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Mondo Proclub

/// Mondo Proclub in breve: gli aggiornamenti da fare prima della partita e
/// l'ultimo video.
class MondoPanel extends ConsumerWidget {
  const MondoPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final me = ref.watch(profileProvider).value;
    final videos = ref.watch(sharedLinksProvider(LinkCategory.video)).value;
    final news = ref.watch(newsProvider).value ?? const <NewsItem>[];
    final now = DateTime.now();

    final latest =
        (videos ?? const <SharedLink>[]).where((l) => l.isPublished).toList()
          ..sort(
            (a, b) => (b.publishedAt ?? b.createdAt ?? DateTime(2000))
                .compareTo(a.publishedAt ?? a.createdAt ?? DateTime(2000)),
          );
    final video = latest.firstOrNull;
    final gameUpdate = news
        .where((n) => n.isGameUpdate && n.isRecent(now))
        .firstOrNull;
    final consoleUpdate = news
        .where(
          (n) =>
              n.isConsoleUpdate &&
              n.isRecent(now) &&
              n.platform != null &&
              n.platform == me?.platform,
        )
        .firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('MONDO PROCLUB', style: _cardTitle(p))),
            TextButton(
              onPressed: () => context.go('/mondo'),
              child: const Text('Vedi tutto'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (gameUpdate != null) ...[
          _UpdateRow(
            item: gameUpdate,
            title: 'Aggiorna FC 27 prima della partita',
          ),
          const SizedBox(height: 10),
        ],
        if (consoleUpdate != null) ...[
          _UpdateRow(
            item: consoleUpdate,
            title:
                'Aggiorna la ${platformLabel(consoleUpdate.platform)} prima della partita',
          ),
          const SizedBox(height: 10),
        ],
        if (video != null)
          _LatestVideo(video: video)
        else
          AppCard(
            radius: 16,
            child: Text(
              'Nessun video ancora: proponine uno al Direttivo.',
              style: TextStyle(color: p.textMuted, fontSize: 15),
            ),
          ),
      ],
    );
  }
}

/// Un aggiornamento da fare (gioco o console): conta oggi, quindi bordo oro.
class _UpdateRow extends StatelessWidget {
  const _UpdateRow({required this.item, required this.title});
  final NewsItem item;
  final String title;

  @override
  Widget build(BuildContext context) => AppCard(
    important: true,
    radius: 16,
    padding: const EdgeInsets.all(14),
    onTap: () => openNews(item.url),
    child: Row(
      children: [
        const IconTile(Icons.download_rounded, solid: true),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  color: context.pal.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// L'ultimo video pubblicato: anteprima grande con il pulsante oro e il titolo.
class _LatestVideo extends StatelessWidget {
  const _LatestVideo({required this.video});
  final SharedLink video;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final id = youtubeId(video.url);
    final placeholder = ColoredBox(color: p.surfaceHigh);
    return AppCard(
      radius: 16,
      padding: EdgeInsets.zero,
      onTap: () => openSharedLink(video.url),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 168,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (id == null)
                  placeholder
                else
                  Image.network(
                    'https://img.youtube.com/vi/$id/mqdefault.jpg',
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => placeholder,
                  ),
                Center(
                  child: SizedBox.square(
                    dimension: 56,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.accent,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        size: 30,
                        color: p.onAccent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('Ultimo video'),
                const SizedBox(height: 2),
                Text(
                  video.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Quanto manca alla partita ([startsAt]) da [now], tutti e due in ora italiana: "Stasera",
/// "Domani", "Tra 3 giorni".
@visibleForTesting
String countdownLabel(DateTime now, DateTime startsAt) {
  final days = DateTime.utc(
    startsAt.year,
    startsAt.month,
    startsAt.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return switch (days) {
    <= 0 => startsAt.hour >= 18 ? 'Stasera' : 'Oggi',
    1 => 'Domani',
    _ => 'Tra $days giorni',
  };
}
