import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/async_view.dart';
import '../../shared/big_text.dart';
import '../../shared/ui.dart';
import '../formazione/formazione_page.dart' show formationPath;
import '../presenze/evening.dart';
import '../risultati/event_results.dart';
import '../risultati/match.dart';
import '../risultati/matches_repository.dart';
import '../risultati/opponent_crest.dart';
import '../risultati/result_ui.dart';
import '../risultati/risultati_page.dart' show MatchList;
import '../risultati/versus.dart';
import 'breaks_page.dart';
import 'club_break.dart';
import 'club_event.dart';
import 'event_editor.dart';
import 'events_repository.dart';

/// I prossimi [count] appuntamenti dopo [now] (un istante), dal più vicino: non si conta
/// sull'ordine in cui arrivano gli eventi.
List<ClubEvent> upcomingEvents(
  Iterable<ClubEvent> events,
  DateTime now, {
  int count = 5,
}) {
  final from = italianClock(now);
  return sortedByStart(events.where((e) => e.startsAt.isAfter(from)))
      .take(count)
      .toList();
}

/// Il giorno (italiano) di un evento.
DateTime _dayOf(ClubEvent e) =>
    DateTime(e.startsAt.year, e.startsAt.month, e.startsAt.day);

/// Calendario (scheda di Partite): solo ciò che cambia rispetto all'allenamento delle
/// serate (dal lunedì al venerdì), questa settimana e più avanti, e gli ultimi risultati.
class CalendarioPage extends ConsumerStatefulWidget {
  const CalendarioPage({super.key});

  @override
  ConsumerState<CalendarioPage> createState() => _CalendarioPageState();
}

class _CalendarioPageState extends ConsumerState<CalendarioPage> {
  /// Squadra dei filtri (null = tutte); all'apertura quella del membro.
  late Team? _team = mainTeam(
    ref.read(profileProvider).value?.teams ?? const {Team.milanac},
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final isDirettivo = ref.watch(profileProvider).value?.isDirettivo ?? false;
    final events = ref.watch(eventsProvider);
    final matches = ref.watch(matchesProvider).value ?? const <ClubMatch>[];
    final breaks = ref.watch(clubBreaksProvider) ?? const <ClubBreak>[];
    final now = ref.watch(clockProvider)();
    // Oggi in Italia: gli eventi sono già in ora italiana.
    final today = italianDay(now);
    final monday = DateTime(
      today.year,
      today.month,
      today.day - (today.weekday - 1),
    );
    final nextMonday = DateTime(monday.year, monday.month, monday.day + 7);

    bool shows(Team? team) => _team == null || team == null || team == _team;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: isDirettivo
          ? LimitedText(
              child: FloatingActionButton.extended(
                onPressed: () => showEventEditor(context, day: today),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Nuovo evento'),
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in [...Team.values, null])
                    FilterPill(
                      label: t == null ? 'Tutte' : teamTabLabel(t),
                      selected: _team == t,
                      onTap: () => setState(() => _team = t),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: AsyncView(
              value: events,
              onRetry: () => ref.invalidate(eventsProvider),
              data: (all) {
                final mine = [
                  for (final e in all)
                    if (shows(e.team)) e,
                ];
                final thisWeek = sortedByStart(
                  mine.where(
                    (e) =>
                        !_dayOf(e).isBefore(today) &&
                        _dayOf(e).isBefore(nextMonday),
                  ),
                );
                final later = upcomingEvents(
                  mine.where((e) => !_dayOf(e).isBefore(nextMonday)),
                  now,
                );
                // Le pause in corso e quelle che iniziano entro un mese.
                final soon = DateTime(today.year, today.month + 1, today.day);
                final pauses = [
                  for (final b in breaks)
                    if (shows(b.team) &&
                        !b.endsOn.isBefore(today) &&
                        !b.startsOn.isAfter(soon))
                      b,
                ];
                // Fino a venerdì nessun allenamento: la settimana è tutta in pausa.
                final weekOff = [
                  for (
                    var d = today;
                    d.isBefore(nextMonday) && isClubWeekday(d);
                    d = DateTime(d.year, d.month, d.day + 1)
                  )
                    breakOn(
                      breaks,
                      d,
                      _team == null ? {...Team.values} : {_team!},
                    ),
                ];
                final results =
                    matches
                        .where(
                          (m) =>
                              shows(m.team) &&
                              m.outcome != MatchOutcome.daGiocare,
                        )
                        .toList()
                      ..sort(newestMatchFirst);
                // La prossima partita, ovunque sia nell'elenco.
                final poster = [
                  ...thisWeek,
                  ...later,
                ].where((e) => e.type.isMatch).firstOrNull;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  children: [
                    if (pauses.isNotEmpty) ...[
                      AppCard(
                        important: true,
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (final (i, b) in pauses.indexed) ...[
                              if (i > 0) Divider(indent: 66, color: p.divider),
                              BreakRow(
                                pause: b,
                                onTap: isDirettivo
                                    ? () => showBreakEditor(context, pause: b)
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    const SectionLabel('Questa settimana'),
                    const SizedBox(height: 10),
                    _EventList(
                      events: thisWeek,
                      poster: poster,
                      showTeam: _team == null,
                      editable: isDirettivo,
                      empty: weekOff.isNotEmpty && !weekOff.contains(null)
                          ? 'Questa settimana niente allenamenti: il club è in pausa.'
                          : 'Questa settimana solo gli allenamenti.',
                    ),
                    if (later.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      const SectionLabel('Più avanti'),
                      const SizedBox(height: 10),
                      _EventList(
                        events: later,
                        poster: poster,
                        showTeam: _team == null,
                        editable: isDirettivo,
                        showMonth: true,
                      ),
                    ],
                    if (results.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SectionLabel(
                        'Ultimi risultati',
                        trailing: TextButton(
                          onPressed: () =>
                              context.go('/partite?scheda=risultati'),
                          child: const Text('Tutti'),
                        ),
                      ),
                      const SizedBox(height: 4),
                      MatchList(matches: results.take(3).toList()),
                    ],
                    const SizedBox(height: 18),
                    Text(
                      'Dal lunedì al venerdì allenamento, $eveningHours; '
                      'sabato e domenica si gioca solo con un evento. '
                      'Qui trovi solo ciò che cambia.',
                      style: TextStyle(color: p.textMuted, fontSize: 14),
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

/// Gli eventi in una card, uno per riga, con la data in tessera.
class _EventList extends StatelessWidget {
  const _EventList({
    required this.events,
    required this.showTeam,
    required this.editable,
    this.poster,
    this.showMonth = false,
    this.empty,
  });
  final List<ClubEvent> events;

  /// La partita da mostrare come locandina, se è tra queste.
  final ClubEvent? poster;
  final bool showTeam;
  final bool editable;
  final bool showMonth;
  final String? empty;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    if (events.isEmpty) {
      return AppCard(
        child: Text(
          empty ?? '',
          style: TextStyle(color: p.textMuted, fontSize: 15),
        ),
      );
    }
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, e) in events.indexed) ...[
            if (i > 0) Divider(indent: 16, endIndent: 16, color: p.divider),
            EventRow(
              event: e,
              poster: e == poster,
              showTeam: showTeam,
              showMonth: showMonth,
              onTap: e.id.isEmpty
                  ? null
                  : () => showEventDetails(context, e, editable: editable),
            ),
          ],
        ],
      ),
    );
  }
}

/// Un evento: data in tessera, titolo, ora e tipo. Le partite ufficiali sono in
/// evidenza, con "Vedi formazione".
class EventRow extends StatelessWidget {
  const EventRow({
    super.key,
    required this.event,
    this.poster = false,
    this.showTeam = false,
    this.showMonth = false,
    this.onTap,
  });
  final ClubEvent event;

  /// Come locandina, con gli stemmi (solo se il titolo dice l'avversario).
  final bool poster;
  final bool showTeam;

  /// Il mese sotto il giorno (eventi lontani).
  final bool showMonth;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (poster) {
      final opponent = matchHeadline(event, Team.milanac).opponent;
      if (opponent != null) {
        return _MatchPoster(event: event, opponent: opponent, onTap: onTap);
      }
    }
    final p = context.pal;
    final official = event.type == EventType.torneo;
    final dateColor = official ? p.accentText : p.text;
    final subtitle = [
      DateFormat('HH:mm').format(event.startsAt),
      event.type.label,
      if (showTeam && event.team != null) teamTabLabel(event.team!),
      if (event.location != null && event.location!.isNotEmpty) event.location!,
    ].join(' · ');
    return Material(
      color: official ? (p.isDark ? p.hero : p.accentTint) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              SizedBox(
                // Il giorno resta su una riga anche con il testo grande.
                width: MediaQuery.textScalerOf(context).scale(28).clamp(48, 56),
                child: Column(
                  children: [
                    Text(
                      DateFormat(
                        'E',
                        'it',
                      ).format(event.startsAt).toUpperCase(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: official ? p.accentText : p.textMuted,
                      ),
                    ),
                    Text(
                      '${event.startsAt.day}',
                      style: TextStyle(
                        fontFamily: sportFont,
                        fontWeight: FontWeight.w600,
                        fontSize: 24,
                        height: 1.1,
                        color: dateColor,
                      ),
                    ),
                    if (showMonth)
                      Text(
                        DateFormat(
                          'MMM',
                          'it',
                        ).format(event.startsAt).toUpperCase(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: official ? p.accentText : p.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 14, color: p.textMuted),
                    ),
                    if (official) ...[
                      // Il pulsante ha già 6 punti di margine per il tocco. Apre la
                      // formazione della squadra della partita.
                      _GoldPill(
                        label: 'Vedi formazione',
                        onTap: () => context.push(formationPath(event.team)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La prossima partita come locandina: gli stemmi ai lati di giorno e ora (o del risultato,
/// appena c'è). Sempre scura, come in Home.
class _MatchPoster extends ConsumerWidget {
  const _MatchPoster({
    required this.event,
    required this.opponent,
    required this.onTap,
  });
  final ClubEvent event;
  final String opponent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final team =
        event.team ??
        mainTeam(
          ref.watch(profileProvider).value?.teams ?? const {Team.milanac},
        );
    final result = ref.watch(eventResultsProvider)[event.id];
    final played = hasResult(result);
    final detail = [
      matchHeadline(event, team).detail ?? event.type.label,
      if (event.location != null && event.location!.isNotEmpty) event.location!,
    ].join(' · ');
    return Stack(
      children: [
        Positioned.fill(child: VersusBackdrop(opponent: opponent)),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 16, 10, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Fixture(
                    home: FixtureSide(team.label, const ClubCrest(size: 60)),
                    away: FixtureSide(
                      opponent,
                      OpponentCrest(opponent, size: 60),
                    ),
                    middle: Column(
                      children: [
                        Text(
                          DateFormat(
                            'EEE d MMM',
                            'it',
                          ).format(event.startsAt).toUpperCase(),
                          style: posterLabel,
                        ),
                        Text(
                          played
                              ? scoreText(result!)
                              : DateFormat('HH:mm').format(event.startsAt),
                          style: posterName.copyWith(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: HeroText.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    detail,
                    // Quello che sta tra gli stemmi il lettore di schermo non lo legge.
                    semanticsLabel: [
                      played
                          ? 'Finale ${scoreText(result!)}'
                          : DateFormat(
                              "EEEE d MMMM 'alle' HH:mm",
                              'it',
                            ).format(event.startsAt),
                      detail,
                    ].join(', '),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: HeroText.secondary,
                      fontSize: 14,
                    ),
                  ),
                  if (event.type == EventType.torneo)
                    Center(
                      child: _GoldPill(
                        label: 'Vedi formazione',
                        gold: true,
                        onTap: () => context.push(formationPath(event.team)),
                      ),
                    )
                  else
                    const SizedBox(height: 4),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Pillola oro piena: l'azione principale della riga. Larga quanto il testo, alta 36
/// punti, ma si tocca su 48.
class _GoldPill extends StatelessWidget {
  const _GoldPill({
    required this.label,
    required this.onTap,
    this.gold = false,
  });
  final String label;
  final VoidCallback onTap;

  /// Oro anche nel tema chiaro: sta su un fondo sempre scuro.
  final bool gold;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onTap,
    style: FilledButton.styleFrom(
      backgroundColor: gold ? MilanacColors.gold : null,
      foregroundColor: gold ? MilanacColors.ink : null,
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      tapTargetSize: MaterialTapTargetSize.padded,
      shape: const StadiumBorder(),
      textStyle: const TextStyle(
        fontFamily: bodyFont,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    ),
    child: Text(label),
  );
}
