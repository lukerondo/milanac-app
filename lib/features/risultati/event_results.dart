import 'dart:async';

import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clock.dart';
import '../../core/config.dart';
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
/// all'evento o, per i risultati scritti a mano, quello della stessa sera, della stessa squadra
/// e dello stesso avversario (prima se il nome è uguale, poi se gli somiglia). Quello di
/// un'altra partita della serata non è di nessun evento.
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
  for (final sameOpponent in [_sameName, similarName]) {
    for (final e in games) {
      if (found.containsKey(e.id)) continue;
      final m = loose
          .where(
            (m) =>
                DateUtils.isSameDay(m.playedAt, e.startsAt) &&
                (e.team == null || e.team == m.team) &&
                switch (matchHeadline(e, m.team).opponent) {
                  final opponent? => sameOpponent(m.opponent, opponent),
                  // Il titolo non dice contro chi si gioca.
                  null => sameOpponent == similarName,
                },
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
bool _sameName(String a, String b) => _letters(a) == _letters(b);

/// Lo stesso nome, o lo stesso accorciato ("Prova" per "Real Prova").
bool similarName(String a, String b) {
  final x = _letters(a), y = _letters(b);
  return x.isNotEmpty && y.isNotEmpty && (x.contains(y) || y.contains(x));
}

/// Senza accenti: "Città", "Citta" e "Citta'" sono lo stesso avversario (come `opponent_key`
/// nel database).
String _letters(String s) => s
    .toLowerCase()
    .replaceAllMapped(
      RegExp('[$_accented]'),
      (m) => _plain[_accented.indexOf(m[0]!)],
    )
    .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

const _accented = 'àáâãäåèéêëìíîïòóôõöùúûüçñ';
const _plain = 'aaaaaaeeeeiiiiooooouuuucn';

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
  // L'app può restare aperta tutta la sera: la partita compare quando il risultato si può
  // scrivere. Demo e test: nessun timer in sospeso, come per l'orologio.
  if (untilNextResult(events, now) case final wait? when !AppConfig.isDemo) {
    final timer = Timer(wait, ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  final results = ref.watch(eventResultsProvider);
  return [
    for (final e in sortedByStart(events).reversed)
      if (canHaveResult(e, now) &&
          now.difference(e.startsAt) < resultWindow &&
          !hasResult(results[e.id]))
        e,
  ];
});

/// Quanto manca a quando si potrà scrivere il risultato della prossima partita di [events]
/// (null = nessuna entro un giorno). Per quelle più lontane basta l'orologio, che ricomincia
/// ogni mezzanotte: sul web un'attesa di oltre 24 giorni finirebbe subito, all'infinito. [now]
/// in ora italiana.
Duration? untilNextResult(Iterable<ClubEvent> events, DateTime now) {
  final wait = sortedByStart(
    events.where((e) => e.type.isMatch && !canHaveResult(e, now)),
  ).firstOrNull?.startsAt.add(resultFrom).difference(now);
  return wait == null || wait.inDays > 0 ? null : wait;
}

/// C'è già il punteggio?
bool hasResult(ClubMatch? m) =>
    m != null && m.outcome != MatchOutcome.daGiocare;

/// "vs Real Prova", o il titolo dell'evento se non dice l'avversario.
String eventVersus(ClubEvent e) {
  final opponent = matchHeadline(e, e.team ?? Team.milanac).opponent;
  return opponent == null ? e.title : 'vs $opponent';
}
