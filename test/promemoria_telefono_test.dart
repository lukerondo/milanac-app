import 'package:flutter/foundation.dart';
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

/// Una partita di lunedì 4 gennaio (o del giorno [day]) alle [hour]:[minute].
ClubEvent _partita({
  String id = 'e1',
  int day = 4,
  int hour = 21,
  int minute = 30,
  Team? team = Team.milanac,
  EventType type = EventType.torneo,
  String title = 'FVPA – 3ª giornata vs Atletico Virtuale',
}) => ClubEvent(
  id: id,
  type: type,
  title: title,
  startsAt: DateTime.utc(2027, 1, day, hour, minute),
  team: team,
);

void main() {
  test(
    'presenze: due promemoria nelle serate delle prossime due settimane',
    () {
      final times = _at(_plan(), '/presenze');
      // Quattordici giorni da lunedì 4: il fine settimana senza eventi non ha serata. Su
      // Android partono presto, perché possono tardare di un'ora e le 18:30 non aspettano.
      expect(times, [
        for (final d in [4, 5, 6, 7, 8, 11, 12, 13, 14, 15]) ...[
          DateTime.utc(2027, 1, d, 17),
          DateTime.utc(2027, 1, d, 17, 30),
        ],
      ]);
      expect(
        _plan().map((r) => r.id).toSet(),
        hasLength(20),
        reason: 'un numero diverso per ogni promemoria',
      );
    },
  );

  test('presenze su iPhone, che è puntuale: 17:45 e 18:10', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(_at(_plan(), '/presenze').take(2), [
      DateTime.utc(2027, 1, 4, 17, 45),
      DateTime.utc(2027, 1, 4, 18, 10),
    ]);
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
    final sera = fromItalianClock(DateTime.utc(2027, 1, 4, 17, 10));
    final times = _at(_plan(now: sera), '/presenze');
    expect(times.first, DateTime.utc(2027, 1, 4, 17, 30));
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
      for (final d in [4, 6, 11, 13]) DateTime.utc(2027, 1, d, 23, 40),
    ]);
  });

  test('partita: un\'ora prima il party, venti minuti prima la lobby', () {
    final plan = _plan(events: [_partita()])
        .where((r) => r.route == '/')
        .toList();
    expect(
      [for (final r in plan) r.at],
      [DateTime.utc(2027, 1, 4, 20, 30), DateTime.utc(2027, 1, 4, 21, 10)],
    );
    expect(
      [for (final r in plan) (r.title, r.body)],
      [
        (
          '⚽ In party alle 21:00',
          'Stasera contro Atletico Virtuale: in lobby alle 21:20, si gioca alle '
              '21:30.',
        ),
        (
          '🎮 In lobby alle 21:20',
          'Stasera contro Atletico Virtuale: si gioca alle 21:30.',
        ),
      ],
    );
    // Numeri fissi: se la partita si sposta di un'ora si riprogrammano gli stessi.
    final spostata = _plan(events: [_partita(hour: 22)])
        .where((r) => r.route == '/')
        .toList();
    expect(spostata.first.at, DateTime.utc(2027, 1, 4, 21, 30));
    expect([for (final r in spostata) r.id], [for (final r in plan) r.id]);
  });

  test('partite: due nella stessa sera hanno quattro promemoria diversi, che non si '
      'confondono con gli altri', () {
    final plan = _plan(
      profile: _direttivo,
      events: [
        _partita(id: 'e2', hour: 22, minute: 30, title: 'Amichevole vs Orsi'),
        _partita(),
      ],
    );
    final serata = plan.where((r) => r.at.day == 4);
    // Due presenze, quattro partite, i risultati.
    expect(serata, hasLength(7));
    expect(plan.map((r) => r.id).toSet(), hasLength(plan.length));
    expect(
      [
        for (final r in serata)
          if (r.route == '/') r.title,
      ],
      [
        '⚽ In party alle 21:00',
        '🎮 In lobby alle 21:20',
        '⚽ In party alle 22:00',
        '🎮 In lobby alle 22:20',
      ],
    );
  });

  test(
    'partite: niente per l\'altra squadra, per chi è assente e per chi li ha '
    'spenti',
    () {
      List<LocalReminder> partita(List<LocalReminder> plan) => [
        for (final r in plan)
          if (r.route == '/') r,
      ];
      expect(partita(_plan(events: [_partita(team: Team.futuro)])), isEmpty);
      expect(
        partita(_plan(events: [_partita(team: null)])),
        hasLength(2),
        reason: 'la partita di tutto il club riguarda anche lui',
      );
      AttendanceEntry risposta(AttendanceStatus s) => AttendanceEntry(
        playerId: 'g1',
        date: DateTime(2027, 1, 4),
        status: s,
      );
      expect(
        partita(
          _plan(
            events: [_partita()],
            attendance: [risposta(AttendanceStatus.assente)],
          ),
        ),
        isEmpty,
      );
      expect(
        partita(
          _plan(
            events: [_partita()],
            attendance: [risposta(AttendanceStatus.ritardo)],
          ),
        ),
        hasLength(2),
      );
      const spento = Profile(
        id: 'g1',
        displayName: 'Giocatore',
        role: ClubRole.giocatore,
        notifyPrefs: NotifyPrefs({NotifyCategory.partite}),
      );
      expect(partita(_plan(profile: spento, events: [_partita()])), isEmpty);
      // Un allenamento o una riunione non sono una partita.
      expect(
        partita(_plan(events: [_partita(type: EventType.allenamento)])),
        isEmpty,
      );
    },
  );

  test('partite: anche in una pausa del club, se sono in calendario', () {
    final plan = _plan(
      events: [_partita()],
      breaks: [
        ClubBreak(
          id: 'b1',
          startsOn: DateTime(2027, 1, 4),
          endsOn: DateTime(2027, 1, 10),
          reason: 'Pausa',
        ),
      ],
    );
    expect(plan.where((r) => r.route == '/'), hasLength(2));
    expect(plan.where((r) => r.at.day == 5), isEmpty);
  });

  test('partite: "Oggi" di pomeriggio; senza avversario resta il titolo', () {
    String body(ClubEvent e) =>
        _plan(events: [e]).firstWhere((r) => r.route == '/').body;
    expect(
      body(_partita(hour: 16, minute: 0, title: 'Coppa vs Lupi')),
      'Oggi contro Lupi: in lobby alle 15:50, si gioca alle 16:00.',
    );
    expect(
      body(_partita(title: 'Finale di coppa')),
      startsWith('Stasera, Finale di coppa: in lobby'),
    );
  });

  test('al massimo 60, i più vicini: iPhone ne tiene 64 e butta gli altri', () {
    final plan = _plan(
      profile: _direttivo,
      events: [
        for (var d = 4; d < 18; d++)
          for (var n = 0; n < 3; n++)
            _partita(id: '$d-$n', day: d, hour: 20 + n),
      ],
    );
    expect(plan, hasLength(maxReminders));
    expect(plan.map((r) => r.id).toSet(), hasLength(maxReminders));
    expect(
      [for (final r in plan) r.at],
      [for (final r in plan) r.at]..sort(),
      reason: 'dal più vicino',
    );
    expect(plan.first.at.day, 4);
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
