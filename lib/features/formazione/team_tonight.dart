import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../calendario/club_break.dart';
import '../calendario/events_repository.dart';
import '../presenze/attendance.dart';
import '../presenze/attendance_repository.dart';
import '../presenze/evening.dart';
import '../rosa/member.dart';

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

  /// La risposta data davvero. null anche per chi alle 18:30 è diventato assente senza
  /// rispondere: chi fa la formazione deve sapere che potrebbe arrivare lo stesso.
  AttendanceEntry? answerOf(String playerId) {
    final entry = answers?[playerId];
    return entry == null || entry.auto ? null : entry;
  }

  /// [members] nello stesso ordine, divisi in chi c'è (anche in ritardo), chi non ha
  /// risposto e chi ha detto che non c'è. null se delle risposte non si sa niente.
  ({List<Member> here, List<Member> silent, List<Member> absent})? split(
    Iterable<Member> members,
  ) {
    if (answers == null) return null;
    final here = <Member>[], silent = <Member>[], absent = <Member>[];
    for (final m in members) {
      final answer = answerOf(m.id);
      (answer == null
              ? silent
              : answer.isPresent
              ? here
              : absent)
          .add(m);
    }
    return (here: here, silent: silent, absent: absent);
  }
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
