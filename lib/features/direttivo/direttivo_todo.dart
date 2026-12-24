import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../shared/shared_links.dart';
import '../calendario/club_break.dart';
import '../calendario/club_event.dart';
import '../calendario/events_repository.dart';
import '../formazione/formation_repository.dart';
import '../moderazione/moderation_repository.dart' show openReportsProvider;
import '../presenze/attendance.dart';
import '../presenze/attendance_repository.dart';
import '../presenze/evening.dart';
import '../risultati/event_results.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';

/// Le cose da fare oggi per il Direttivo: gli stessi numeri nella Sala Direttivo e nel
/// suo pulsante in cima al Club.
@immutable
class DirettivoTodo {
  const DirettivoTodo({
    this.requests = 0,
    this.reports = 0,
    this.results = const [],
    this.missing,
    this.noEvening = false,
    this.paused = false,
    this.toPublish,
    this.proposals = 0,
    this.holiday,
  });

  /// Chi ha chiesto di entrare e aspetta una risposta.
  final int requests;

  /// Messaggi e persone segnalati, da decidere.
  final int reports;

  /// Le partite giocate ancora senza risultato ("vs Real Prova"), dalla più recente.
  final List<String> results;

  /// Chi non ha ancora risposto per stasera (null = dati non arrivati).
  final int? missing;

  /// Stasera nessuno ha la serata (fine settimana senza eventi, o club in pausa).
  final bool noEvening;

  /// Stasera il club è in pausa.
  final bool paused;

  /// Le squadre con la formazione di stasera da pubblicare (null = dati non arrivati).
  final List<Team>? toPublish;

  /// Video proposti dai giocatori.
  final int proposals;

  /// La prossima festa su cui decidere se si gioca (null = nessuna nei prossimi giorni).
  final HolidayStop? holiday;

  /// Quante voci hanno qualcosa da fare.
  int get open => [
    requests,
    reports,
    results.length,
    missing ?? 0,
    toPublish?.length ?? 0,
    proposals,
    holiday == null ? 0 : 1,
  ].where((n) => n > 0).length;

  /// Le prime due, in parole, dalla più urgente ("2 richieste d'ingresso · 5 senza
  /// risposta").
  String get summary {
    final parts = [
      if (requests > 0)
        requests == 1
            ? "1 richiesta d'ingresso"
            : "$requests richieste d'ingresso",
      if (reports > 0)
        reports == 1 ? '1 segnalazione' : '$reports segnalazioni',
      if (results.isNotEmpty)
        results.length == 1
            ? 'Risultato ${results.single}'
            : '${results.length} risultati da inserire',
      if (holiday != null) '${holiday!.name}: si gioca?',
      if ((missing ?? 0) > 0) '$missing senza risposta',
      if (toPublish case final teams? when teams.isNotEmpty)
        teams.length == 1
            ? 'Formazione del ${teams.single.short} da pubblicare'
            : '${teams.length} formazioni da pubblicare',
      if (proposals > 0)
        proposals == 1 ? '1 video proposto' : '$proposals video proposti',
    ];
    return parts.isEmpty
        ? 'Niente da fare, per ora'
        : parts.take(2).join(' · ');
  }

  @override
  bool operator ==(Object other) =>
      other is DirettivoTodo &&
      other.requests == requests &&
      other.reports == reports &&
      listEquals(other.results, results) &&
      other.missing == missing &&
      other.noEvening == noEvening &&
      other.paused == paused &&
      listEquals(other.toPublish, toPublish) &&
      other.proposals == proposals &&
      other.holiday == holiday;

  @override
  int get hashCode => Object.hash(
    requests,
    reports,
    Object.hashAll(results),
    missing,
    noEvening,
    paused,
    toPublish == null ? null : Object.hashAll(toPublish!),
    proposals,
    holiday,
  );
}

/// Chi ha chiesto di entrare e aspetta il Direttivo (0 per chi non ne fa parte): il
/// numero sulla scheda Club.
final entryRequestsProvider = Provider<int>((ref) {
  if (!(ref.watch(profileProvider).value?.isDirettivo ?? false)) return 0;
  return (ref.watch(rosaProvider).value ?? const <Member>[])
      .where((m) => m.active && m.role == ClubRole.pending && m.entryRequested)
      .length;
});

final direttivoTodoProvider = Provider<DirettivoTodo>((ref) {
  final all = ref.watch(rosaProvider).value;
  final members = (all ?? const <Member>[])
      .where((m) => m.active && m.role != ClubRole.pending)
      .toList();
  // Stasera in Italia, come sul server.
  final today = italianDay(ref.watch(clockProvider)());
  final attendance = ref.watch(attendanceProvider).value;
  final eventsLoaded = ref.watch(eventsProvider).value;
  final events = eventsLoaded ?? const <ClubEvent>[];
  final breaksLoaded = ref.watch(clubBreaksProvider);
  final breaks = breaksLoaded ?? const <ClubBreak>[];
  final answered = {
    for (final e in attendance ?? const <AttendanceEntry>[])
      if (e.date == today) e.playerId,
  };
  // Chi ha la serata stasera: tutti dal lunedì al venerdì; sabato e domenica solo chi
  // gioca nella squadra di un evento.
  final expected = playingTonight(members, events, today, breaks: breaks);
  final formations = {
    for (final t in Team.values) t: ref.watch(formationProvider(t)).value,
  };
  return DirettivoTodo(
    requests: ref.watch(entryRequestsProvider),
    reports: ref.watch(openReportsProvider),
    results: [
      for (final e in ref.watch(missingResultsProvider)) eventVersus(e),
    ],
    // Finché i dati non arrivano i numeri restano vuoti (non "tutti senza risposta").
    missing: all == null || attendance == null
        ? null
        : expected.where((m) => !answered.contains(m.id)).length,
    noEvening: all != null && expected.isEmpty,
    paused: breakOn(breaks, today, {...Team.values}) != null,
    // Solo con calendario e pause in mano: altrimenti una festa già decisa ricomparirebbe.
    holiday: eventsLoaded == null || breaksLoaded == null
        ? null
        : holidaysToDecide(
            today: today,
            breaks: breaks,
            events: events,
          ).firstOrNull,
    // Solo le squadre che stasera hanno la serata (nel fine settimana: una partita).
    toPublish: formations.containsValue(null)
        ? null
        : [
            for (final MapEntry(key: team, value: formation)
                in formations.entries)
              if (eveningEvent(events, today, breaks: breaks, teams: {team}) !=
                      null &&
                  (!formation!.isPublishedOn(today) ||
                      formation.hasUnpublishedChanges))
                team,
          ],
    proposals:
        (ref.watch(sharedLinksProvider(LinkCategory.video)).value ??
                const <SharedLink>[])
            .where((l) => !l.isPublished)
            .length,
  );
});
