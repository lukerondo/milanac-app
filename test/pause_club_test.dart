import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/push/local_reminders.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/breaks_page.dart';
import 'package:milanac/features/calendario/club_break.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/direttivo/direttivo_todo.dart';
import 'package:milanac/features/presenze/attendance_repository.dart';
import 'package:milanac/features/presenze/evening.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

DateTime _day(int month, int day, [int year = 2026]) =>
    DateTime(year, month, day);

ClubEvent _event(
  DateTime day, {
  Team? team,
  EventType type = EventType.torneo,
}) => ClubEvent(
  id: 'x${day.month}${day.day}',
  type: type,
  title: 'Coppa vs Lupi',
  team: team,
  startsAt: DateTime.utc(day.year, day.month, day.day, 21, 30),
);

/// L'app con il calendario vuoto in questi giorni: gli eventi della demo girano intorno a
/// oggi e coprirebbero le feste.
Future<ProviderContainer> _start(
  WidgetTester tester,
  DateTime now, {
  List<ClubBreak> breaks = const [],
  DemoAttendanceRepository? attendance,
}) => startAppAt(
  tester,
  now,
  overrides: [
    if (attendance != null)
      attendanceRepositoryProvider.overrideWithValue(attendance),
    breaksRepositoryProvider.overrideWithValue(DemoBreaksRepository(breaks)),
    eventsRepositoryProvider.overrideWithValue(
      DemoEventsRepository(now: italyAt(2026, 5, 4, 12)),
    ),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  final natale = ClubBreak(
    id: 'n',
    startsOn: _day(12, 24),
    endsOn: _day(12, 25),
    reason: 'Natale',
  );
  final futuro = ClubBreak(
    id: 'f',
    startsOn: _day(12, 28),
    endsOn: _day(12, 28),
    team: Team.futuro,
  );

  group('regole (come club_on_break e club_evening sul server)', () {
    test('primo e ultimo giorno compresi, per tutto il club', () {
      for (final teams in [
        {Team.milanac},
        {Team.futuro},
        {Team.milanac, Team.futuro},
      ]) {
        expect(breakOn([natale], _day(12, 23), teams), isNull);
        expect(breakOn([natale], _day(12, 24), teams), natale);
        expect(breakOn([natale], _day(12, 25), teams), natale);
        expect(breakOn([natale], _day(12, 26), teams), isNull);
      }
    });

    test('pausa di una squadra: chi gioca anche nell\'altra ha la serata', () {
      final day = _day(12, 28);
      expect(breakOn([futuro], day, {Team.futuro}), futuro);
      expect(breakOn([futuro], day, {Team.milanac}), isNull);
      expect(breakOn([futuro], day, {Team.milanac, Team.futuro}), isNull);
      // Due pause, una per squadra: ferme tutte e due.
      final milanac = ClubBreak(
        id: 'm',
        startsOn: day,
        endsOn: day,
        team: Team.milanac,
      );
      expect(
        breakOn([futuro, milanac], day, {Team.milanac, Team.futuro}),
        isNotNull,
      );
    });

    test('in pausa niente serata, ma una partita in calendario si gioca', () {
      final day = _day(12, 24);
      expect(eveningEvent(const [], day, breaks: const []), isNotNull);
      expect(eveningEvent(const [], day, breaks: [natale]), isNull);
      final partita = _event(day, team: Team.milanac);
      expect(
        eveningEvent([partita], day, breaks: [natale], teams: {Team.milanac}),
        partita,
      );
      expect(
        eveningEvent([partita], day, breaks: [natale], teams: {Team.futuro}),
        isNull,
      );
      // Una riunione non fa serata.
      expect(
        eveningEvent(
          [_event(day, type: EventType.riunione)],
          day,
          breaks: [natale],
        ),
        isNull,
      );
    });

    test('la prossima serata salta la pausa e il fine settimana', () {
      final next = nextEvening(const [], _day(12, 23), breaks: [natale]);
      expect(
        next.day,
        _day(12, 28),
        reason: 'il 26 e il 27 sono sabato e domenica',
      );
      expect(next.event.type, EventType.allenamento);
    });
  });

  group('feste', () {
    test('Pasqua e Pasquetta', () {
      expect(easterSunday(2026), _day(4, 5));
      expect(easterSunday(2027), _day(3, 28, 2027));
      expect(easterSunday(2030), _day(4, 21, 2030));
      expect(italianHolidays(2027)[_day(3, 29, 2027)], 'Pasquetta');
    });

    test('da decidere: solo le serate, i giorni di fila insieme', () {
      expect(
        holidaysToDecide(
          today: _day(12, 24),
          breaks: const [],
          events: const [],
        ),
        [
          (name: 'Natale', from: _day(12, 24), to: _day(12, 25)),
          (name: 'Capodanno', from: _day(12, 31), to: _day(1, 1, 2027)),
        ],
      );
      // Il giorno di Natale resta solo quello.
      expect(
        holidaysToDecide(
          today: _day(12, 25),
          breaks: const [],
          events: const [],
        ).first,
        (name: 'Natale', from: _day(12, 25), to: _day(12, 25)),
      );
    });

    test('con una pausa o un evento la festa è già decisa', () {
      expect(
        holidaysToDecide(
          today: _day(12, 24),
          breaks: [natale],
          events: [_event(_day(12, 31))],
        ),
        [(name: 'Capodanno', from: _day(1, 1, 2027), to: _day(1, 1, 2027))],
      );
      // La pausa di una squadra sola non basta: l'altra giocherebbe.
      expect(
        holidaysToDecide(
          today: _day(1, 5, 2027),
          breaks: [
            ClubBreak(
              startsOn: _day(1, 6, 2027),
              endsOn: _day(1, 6, 2027),
              team: Team.futuro,
            ),
          ],
          events: const [],
        ),
        hasLength(1),
      );
    });
  });

  test('promemoria sul telefono: in pausa non suona niente', () {
    List<DateTime> days(
      List<ClubBreak> breaks, {
      List<ClubEvent> events = const [],
    }) => {
      for (final r in plannedReminders(
        now: italyAt(2026, 12, 23, 9),
        profile: const Profile(
          id: 'd1',
          displayName: 'Direttivo',
          role: ClubRole.direttivo,
          registrationCompleted: true,
        ),
        events: events,
        breaks: breaks,
        attendance: const [],
        matches: const [],
      ))
        DateTime(r.at.year, r.at.month, r.at.day),
    }.toList();

    List<DateTime> evenings(List<int> december, List<int> january) => [
      for (final d in december) _day(12, d),
      for (final d in january) _day(1, d, 2027),
    ];

    expect(days(const []), evenings([23, 24, 25, 28, 29, 30, 31], [1, 4, 5]));
    // I due giorni di pausa non accorciano le due settimane di promemoria.
    expect(days([natale]), evenings([23, 28, 29, 30, 31], [1, 4, 5, 6, 7]));
    // Lunedì 28 in pausa per tutti: nemmeno il promemoria dei risultati.
    final lunedi = ClubBreak(startsOn: _day(12, 28), endsOn: _day(12, 28));
    expect(
      days([natale, lunedi]),
      evenings([23, 29, 30, 31], [1, 4, 5, 6, 7, 8]),
    );
    expect(
      days(
        [natale, lunedi],
        events: [_event(_day(12, 28), team: Team.milanac)],
      ),
      evenings([23, 28, 29, 30, 31], [1, 4, 5, 6, 7, 8]),
    );
    // Due settimane di pausa: chi non riapre l'app ha già il promemoria del giorno in cui si
    // riprende.
    final feste = ClubBreak(startsOn: _day(12, 23), endsOn: _day(1, 6, 2027));
    expect(days([feste]), evenings([], [7, 8, 11, 12, 13, 14, 15, 18, 19, 20]));
  });

  testWidgets('Chi gioca in due squadre, con una ferma, ha la serata con '
      'l\'altra', (tester) async {
    final container = await _start(
      tester,
      italyAt(2026, 12, 28, 17, 50),
      breaks: [
        ClubBreak(
          id: 'm',
          startsOn: _day(12, 28),
          endsOn: _day(12, 28),
          team: Team.milanac,
        ),
      ],
    );
    // Andrea gioca nel MILANAC e nel Futuro.
    container
        .read(demoProfileProvider.notifier)
        .update(
          (p) => Profile(
            id: 'p4',
            displayName: 'Andrea Neri',
            role: ClubRole.giocatore,
            teams: const {Team.milanac, Team.futuro},
            registrationCompleted: true,
            rulesAcceptedVersion: p.rulesAcceptedVersion,
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('CLUB IN PAUSA'), findsNothing);
    expect(find.text('STASERA · MILANAC FUTURO'), findsOneWidget);
    await goToSection(tester, 'Presenze');
    expect(find.text('CLUB IN PAUSA'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Presente'), findsOneWidget);
    // Il selettore è sul Futuro: quella sera gioca lì. Per il MILANAC è pausa.
    await tester.tap(find.text('MILANAC').last);
    await tester.pumpAndSettle();
    expect(find.text('CLUB IN PAUSA'), findsOneWidget);
  });

  testWidgets('Home e Presenze durante una pausa', (tester) async {
    await _start(tester, italyAt(2026, 12, 24, 17), breaks: [natale]);
    expect(find.text('CLUB IN PAUSA'), findsOneWidget);
    expect(find.textContaining('Natale. Niente allenamento'), findsOneWidget);
    expect(find.textContaining('Si riprende: '), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Presente'), findsNothing);

    await goToSection(tester, 'Presenze');
    expect(find.text('CLUB IN PAUSA'), findsOneWidget);
    expect(
      find.textContaining('Natale, da gio 24 dicembre a ven 25 dicembre'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('Giovedì 24.*pausa')), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Presente'), findsNothing);
  });

  testWidgets('Presenze: nei giorni in pausa niente elenco, nemmeno con le '
      'risposte date prima', (tester) async {
    final day = _day(12, 24);
    await _start(
      tester,
      italyAt(2026, 12, 24, 17),
      breaks: [natale],
      attendance: DemoAttendanceRepository(today: day),
    );
    await goToSection(tester, 'Presenze');
    expect(find.text('CLUB IN PAUSA'), findsOneWidget);
    expect(find.textContaining('SENZA RISPOSTA'), findsNothing);
    expect(find.textContaining('PRESENTI ·'), findsNothing);
  });

  testWidgets(
    'Il Direttivo mette in pausa la festa con un tocco, poi la toglie',
    (tester) async {
      final container = await _start(tester, italyAt(2026, 12, 23, 17));
      expect(
        container.read(direttivoTodoProvider).holiday?.name,
        'Natale',
        reason: 'la festa vicina è tra le cose da fare',
      );
      await goToSection(tester, 'Sala Direttivo');
      await tester.tap(find.text('Natale: si gioca?'));
      await tester.pumpAndSettle();
      expect(find.text('PAUSE DEL CLUB'), findsOneWidget);
      expect(find.text('NATALE'), findsOneWidget);
      expect(find.text('Da gio 24 dicembre a ven 25 dicembre'), findsOneWidget);
      expect(find.text('CAPODANNO'), findsOneWidget);

      final stop = find.widgetWithText(FilledButton, 'Metti in pausa').first;
      await tester.tap(stop);
      await tester.pumpAndSettle();
      expect(find.text('Natale: niente serate?'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(container.read(clubBreaksProvider), isEmpty);
      await tester.tap(stop);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conferma'));
      await tester.pumpAndSettle();
      expect(find.text('NATALE'), findsNothing);
      // La card di Capodanno ha i suoi pulsanti, accesi.
      expect(tester.widget<FilledButton>(stop).onPressed, isNotNull);
      expect(find.text('Pausa · Natale'), findsOneWidget);
      expect(container.read(clubBreaksProvider), [
        ClubBreak(
          id: 'p1',
          startsOn: _day(12, 24),
          endsOn: _day(12, 25),
          reason: 'Natale',
        ),
      ]);
      expect(container.read(direttivoTodoProvider).holiday?.name, 'Capodanno');

      // Tolta la pausa si torna a giocare.
      await tester.tap(find.text('Pausa · Natale'));
      await tester.pumpAndSettle();
      expect(find.text('MODIFICA PAUSA'), findsOneWidget);
      await tester.tap(find.text('Togli la pausa: si gioca'));
      await tester.pumpAndSettle();
      expect(container.read(clubBreaksProvider), isEmpty);
      expect(find.text('NATALE'), findsOneWidget);
    },
  );

  testWidgets('Nuova pausa per una squadra sola, con il motivo', (
    tester,
  ) async {
    final container = await _start(tester, italyAt(2026, 11, 10, 17));
    await goToSection(tester, 'Sala Direttivo');
    await scrollAndTap(tester, find.text('Pause del club'));
    expect(find.byType(BreaksPage), findsOneWidget);
    expect(find.textContaining('Nessuna pausa'), findsOneWidget);
    await tester.tap(find.text('Nuova pausa'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(GestureDetector, 'FUTURO').first);
    await tester.pumpAndSettle();
    expect(
      find.text('Chi gioca anche nell\'altra squadra ha comunque la serata.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'Manutenzione');
    await tester.tap(find.widgetWithText(FilledButton, 'Metti in pausa'));
    await tester.pumpAndSettle();
    expect(find.text('Pausa · Manutenzione'), findsOneWidget);
    expect(find.text('Mar 10 novembre · solo FUTURO'), findsOneWidget);
    expect(container.read(clubBreaksProvider)!.single.team, Team.futuro);
    // La demo è del MILANAC: la sua serata resta.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await goToSection(tester, 'Home');
    expect(find.text('CLUB IN PAUSA'), findsNothing);
  });

  testWidgets('Calendario: la pausa si vede, e la settimana lo dice', (
    tester,
  ) async {
    await _start(tester, italyAt(2026, 12, 24, 17), breaks: [natale]);
    await goToSection(tester, 'Calendario');
    expect(find.text('Pausa · Natale'), findsOneWidget);
    expect(find.text('Da gio 24 dicembre a ven 25 dicembre'), findsOneWidget);
    expect(
      find.text('Questa settimana niente allenamenti: il club è in pausa.'),
      findsOneWidget,
    );
  });
}
