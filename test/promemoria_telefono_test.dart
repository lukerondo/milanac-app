import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/core/auth/notify_prefs.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/italian_time.dart';
import 'package:milanac/core/push/local_reminders.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/club_break.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/risultati/match.dart';

// Lunedì 4 gennaio 2027, ore italiane (inverno: UTC+1).
final _lunedi = fromItalianClock(DateTime.utc(2027, 1, 4, 9));

const _giocatore = Profile(
  id: 'g1',
  displayName: 'Giocatore',
  role: ClubRole.giocatore,
  registrationCompleted: true,
);

const _direttivo = Profile(
  id: 'd1',
  displayName: 'Direttivo',
  role: ClubRole.direttivo,
  registrationCompleted: true,
);

List<LocalReminder> _plan({
  DateTime? now,
  Profile profile = _giocatore,
  List<ClubEvent> events = const [],
  List<ClubBreak> breaks = const [],
  List<AttendanceEntry> attendance = const [],
  List<ClubMatch> matches = const [],
}) => plannedReminders(
  now: now ?? _lunedi,
  profile: profile,
  events: events,
  breaks: breaks,
  attendance: attendance,
  matches: matches,
);

List<DateTime> _at(List<LocalReminder> rs, String route) => [
  for (final r in rs)
    if (r.route == route) r.at,
];

void main() {
  test('presenze: due promemoria nelle serate dal lunedì al venerdì', () {
    final times = _at(_plan(), '/presenze');
    // Sette giorni da lunedì 4: le serate da lunedì 4 a venerdì 8 (il fine settimana
    // senza eventi non ha serata).
    expect(times, [
      for (final d in [4, 5, 6, 7, 8]) ...[
        DateTime.utc(2027, 1, d, 17, 45),
        DateTime.utc(2027, 1, d, 18, 10),
      ],
    ]);
    expect(
      _plan().where((r) => r.route == '/presenze').map((r) => r.id).toSet(),
      hasLength(10),
      reason: 'un numero diverso per ogni promemoria',
    );
  });

  test(
    'presenze: chi ha già risposto per un giorno non riceve il promemoria',
    () {
      final times = _at(
        _plan(
          attendance: [
            AttendanceEntry(
              playerId: 'g1',
              date: DateTime(2027, 1, 5),
              status: AttendanceStatus.presente,
            ),
            // La risposta di un altro non conta.
            AttendanceEntry(
              playerId: 'altro',
              date: DateTime(2027, 1, 6),
              status: AttendanceStatus.assente,
            ),
          ],
        ),
        '/presenze',
      );
      expect(times.where((t) => t.day == 5), isEmpty);
      expect(times.where((t) => t.day == 6), hasLength(2));
    },
  );

  test('presenze: passati gli orari di oggi restano solo i giorni dopo', () {
    final sera = fromItalianClock(DateTime.utc(2027, 1, 4, 18));
    final times = _at(_plan(now: sera), '/presenze');
    expect(times.first, DateTime.utc(2027, 1, 4, 18, 10));
    final tardi = fromItalianClock(DateTime.utc(2027, 1, 4, 18, 31));
    expect(_at(_plan(now: tardi), '/presenze').first.day, 5);
  });

  test('presenze: sabato solo con un evento della propria squadra', () {
    final futuro = ClubEvent(
      id: 'e1',
      type: EventType.amichevole,
      title: 'Amichevole',
      startsAt: DateTime.utc(2027, 1, 9, 21, 30),
      team: Team.futuro,
    );
    expect(
      _at(_plan(events: [futuro]), '/presenze').where((t) => t.day == 9),
      isEmpty,
    );
    const delFuturo = Profile(
      id: 'g2',
      displayName: 'Futuro',
      role: ClubRole.giocatore,
      teams: {Team.futuro},
    );
    expect(
      _at(
        _plan(profile: delFuturo, events: [futuro]),
        '/presenze',
      ).where((t) => t.day == 9),
      hasLength(2),
    );
  });

  test('presenze spente in Impostazioni: nessun promemoria', () {
    const spento = Profile(
      id: 'g1',
      displayName: 'Giocatore',
      role: ClubRole.giocatore,
      notifyPrefs: NotifyPrefs({NotifyCategory.presenze}),
    );
    expect(_plan(profile: spento), isEmpty);
  });

  test('chi non è ancora nel club o è stato rimosso: niente', () {
    const inAttesa = Profile(id: 'p', displayName: 'P', role: ClubRole.pending);
    const rimosso = Profile(
      id: 'r',
      displayName: 'R',
      role: ClubRole.giocatore,
      active: false,
    );
    expect(_plan(profile: inAttesa), isEmpty);
    expect(_plan(profile: rimosso), isEmpty);
  });

  test('risultati: solo il Direttivo, il lunedì e il mercoledì alle 23:40', () {
    expect(_at(_plan(), '/partite?scheda=risultati'), isEmpty);
    expect(_at(_plan(profile: _direttivo), '/partite?scheda=risultati'), [
      DateTime.utc(2027, 1, 4, 23, 40),
      DateTime.utc(2027, 1, 6, 23, 40),
    ]);
  });

  test('risultati già inseriti stasera: niente promemoria per stasera', () {
    final partita = ClubEvent(
      id: 'e2',
      type: EventType.torneo,
      title: 'FVPA vs Lupi',
      startsAt: DateTime.utc(2027, 1, 4, 21, 30),
      team: Team.milanac,
    );
    ClubMatch risultato({int? gol}) => ClubMatch(
      id: 'm1',
      kind: MatchKind.torneo,
      opponent: 'Lupi',
      playedAt: DateTime.utc(2027, 1, 4, 21, 30),
      goalsFor: gol,
      goalsAgainst: gol == null ? null : 0,
    );
    List<DateTime> results(List<ClubMatch> m) => _at(
      _plan(profile: _direttivo, events: [partita], matches: m),
      '/partite?scheda=risultati',
    );
    expect(results([risultato(gol: 2)]).where((t) => t.day == 4), isEmpty);
    // Partita senza gol: ancora da giocare, il promemoria resta.
    expect(results([risultato()]).where((t) => t.day == 4), hasLength(1));
    // Il risultato di un'altra squadra non basta.
    final futuro = ClubMatch(
      id: 'm2',
      kind: MatchKind.torneo,
      opponent: 'Orsi',
      playedAt: DateTime.utc(2027, 1, 4, 22),
      goalsFor: 1,
      goalsAgainst: 1,
      team: Team.futuro,
    );
    expect(results([futuro]).where((t) => t.day == 4), hasLength(1));
  });
}
