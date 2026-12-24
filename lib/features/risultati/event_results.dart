import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../calendario/club_event.dart';
import '../calendario/events_repository.dart';
import '../presenze/evening.dart' show matchHeadline;
import 'match.dart';
import 'matches_repository.dart';

/// Da quanto dopo il calcio d'inizio si scrive il risultato: una partita di FC dura una
/// ventina di minuti.
const resultFrom = Duration(minutes: 20);

/// Per quanto tempo un risultato che manca resta tra le cose da fare.
const resultWindow = Duration(days: 7);

/// La partita [e] è cominciata da abbastanza per scriverne il risultato? [now] in ora
/// italiana.
bool canHaveResult(ClubEvent e, DateTime now) =>
    e.type.isMatch && !now.isBefore(e.startsAt.add(resultFrom));

/// Il risultato di ogni partita in calendario (id dell'evento → partita): quello collegato
/// all'evento o, per i risultati scritti a mano, quello della stessa sera e della stessa
/// squadra (prima se è uguale anche l'avversario, poi in ordine).
Map<String, ClubMatch> resultsByEvent(
  Iterable<ClubEvent> events,
  Iterable<ClubMatch> matches,
) {
  final games = sortedByStart(events.where((e) => e.type.isMatch));
  final ids = {for (final e in games) e.id};
  final found = <String, ClubMatch>{};
  final loose = <ClubMatch>[];
  for (final m in matches.toList()..sort((a, b) => newestMatchFirst(b, a))) {
    final id = m.eventId;
    if (id == null) {
      loose.add(m);
    } else if (ids.contains(id) &&
        // Due per la stessa partita: conta quella giocata.
        (found[id]?.outcome ?? MatchOutcome.daGiocare) ==
            MatchOutcome.daGiocare) {
      found[id] = m;
    }
  }
  for (final sameOpponent in [true, false]) {
    for (final e in games) {
      if (found.containsKey(e.id)) continue;
      final m = loose
          .where(
            (m) =>
                DateUtils.isSameDay(m.playedAt, e.startsAt) &&
                (e.team == null || e.team == m.team) &&
                (!sameOpponent ||
                    sameName(
                      m.opponent,
                      matchHeadline(e, m.team).opponent ?? '',
                    )),
          )
          .firstOrNull;
      if (m == null) continue;
      found[e.id] = m;
      loose.remove(m);
    }
  }
  return found;
}

/// Lo stesso nome, senza badare a maiuscole, spazi e punteggiatura.
bool sameName(String a, String b) => _letters(a) == _letters(b);

String _letters(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// Le partite in calendario con il loro risultato (vedi [resultsByEvent]).
final eventResultsProvider = Provider<Map<String, ClubMatch>>(
  (ref) => resultsByEvent(
    ref.watch(eventsProvider).value ?? const [],
    ref.watch(matchesProvider).value ?? const [],
  ),
);

/// Le partite della settimana già giocate e ancora senza risultato, dalla più recente: il
/// Direttivo lo scrive da lì. Vuoto finché calendario e risultati non sono arrivati.
final missingResultsProvider = Provider<List<ClubEvent>>((ref) {
  final events = ref.watch(eventsProvider).value;
  if (events == null || ref.watch(matchesProvider).value == null) {
    return const [];
  }
  final now = italianClock(ref.watch(clockProvider)());
  final results = ref.watch(eventResultsProvider);
  return [
    for (final e in sortedByStart(events).reversed)
      if (canHaveResult(e, now) &&
          now.difference(e.startsAt) < resultWindow &&
          !hasResult(results[e.id]))
        e,
  ];
});

/// C'è già il punteggio?
bool hasResult(ClubMatch? m) =>
    m != null && m.outcome != MatchOutcome.daGiocare;

/// "vs Real Prova", o il titolo dell'evento se non dice l'avversario.
String eventVersus(ClubEvent e) {
  final opponent = matchHeadline(e, e.team ?? Team.milanac).opponent;
  return opponent == null ? e.title : 'vs $opponent';
}
