import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/presenze/attendance_repository.dart';
import 'package:milanac/features/presenze/tonight_attendance.dart';
import 'package:milanac/features/rosa/member.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

/// Lunedì 12 ottobre 2026. [reached]: a quanti arriva il sollecito; [closed]: le 18:30 sono
/// passate e chi non ha risposto è segnato assente dal server.
class _Server extends DemoAttendanceRepository {
  _Server({this.reached, this.closed = false}) : super(today: _tonight);
  final int? reached;
  final bool closed;

  @override
  Future<int?> remindMissing() async => reached;

  @override
  Stream<List<AttendanceEntry>> watchSince(DateTime from) => super
      .watchSince(from)
      .map(
        (entries) => [
          ...entries,
          if (closed)
            for (final id in ['demo', 'p3', 'p4', 'p6'])
              if (!entries.any((e) => e.key == (id, _tonight)))
                AttendanceEntry(
                  playerId: id,
                  date: _tonight,
                  status: AttendanceStatus.assente,
                  auto: true,
                ),
        ],
      );
}

final _tonight = DateTime(2026, 10, 12);

Future<void> _open(WidgetTester tester, int hour, _Server server) async {
  await startAppAt(
    tester,
    italyAt(2026, 10, 12, hour),
    overrides: [attendanceRepositoryProvider.overrideWithValue(server)],
  );
  await goToSection(tester, 'Sala Direttivo');
  await tester.tap(find.text('Senza risposta stasera'));
  // Uno schermo alto: l'elenco si vede tutto.
  tester.view.physicalSize = const Size(1080, 6000);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets('chi manca si segna con un tocco, e lo sbaglio si annulla', (
    tester,
  ) async {
    await _open(tester, 17, _Server());
    expect(find.text('SENZA RISPOSTA · 4'), findsOneWidget);
    // Anche con il lettore di schermo si sa di chi è, e si può premere.
    final button = find.bySemanticsLabel('Segna Luca Bianchi presente');
    expect(
      tester.getSemantics(button),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('SENZA RISPOSTA · 3'), findsOneWidget);
    expect(find.text('Luca Bianchi: presente'), findsOneWidget);
    // Ha risposto: niente più pulsanti, si corregge toccando la riga.
    expect(button, findsNothing);

    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('SENZA RISPOSTA · 4'), findsOneWidget);
  });

  testWidgets('dopo le 18:30 si sistema chi è stato segnato assente da solo', (
    tester,
  ) async {
    await _open(tester, 19, _Server(closed: true));
    // A risposte chiuse un sollecito non serve più.
    expect(find.textContaining('Sollecita'), findsNothing);
    expect(find.text('ASSENTI · 4'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Segna Luca Bianchi in ritardo'));
    await tester.pumpAndSettle();
    // Il ritardo si completa nel foglio, con l'ora e il motivo.
    expect(find.text('ARRIVO IN RITARDO'), findsOneWidget);
    await tester.tap(find.text('Lavoro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conferma'));
    await tester.pumpAndSettle();
    expect(find.text('Luca Bianchi: in ritardo'), findsOneWidget);
    expect(find.text('ASSENTI · 3'), findsOneWidget);
  });

  testWidgets('chi è in tutte e due le squadre: il ritardo parte dalla partita '
      'che si gioca davvero', (tester) async {
    final app = await startAppAt(tester, italyAt(2026, 10, 15, 17));
    await app
        .read(eventsRepositoryProvider)
        .save(
          ClubEvent(
            id: '',
            type: EventType.torneo,
            title: 'Coppa vs Rapid Virtuale',
            team: Team.futuro,
            startsAt: DateTime.utc(2026, 10, 15, 22, 30),
          ),
        );
    await goToSection(tester, 'Sala Direttivo');
    await tester.tap(find.text('Senza risposta stasera'));
    tester.view.physicalSize = const Size(1080, 6000);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Segna Andrea Neri in ritardo'));
    await tester.pumpAndSettle();
    expect(find.text('ARRIVO IN RITARDO'), findsOneWidget);
    expect(find.text('22:45'), findsOneWidget);
    expect(find.text('21:45'), findsNothing);
  });

  for (final (reached, text) in [
    (null, 'Hanno già risposto tutti.'),
    (
      0,
      'Nessuno di loro riceve le notifiche: scrivilo nel gruppo con '
          '"Manda nel gruppo".',
    ),
    (
      1,
      'Notifica inviata a 1 su 4: gli altri non le ricevono, scrivilo nel '
          'gruppo.',
    ),
    (4, 'Notifica inviata a 4 giocatori.'),
  ]) {
    testWidgets('il sollecito dice a quanti arriva davvero ($reached)', (
      tester,
    ) async {
      await _open(tester, 17, _Server(reached: reached));
      await tester.tap(find.text('Sollecita chi manca (4)'));
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
    });
  }

  test('il messaggio per il gruppo dice chi manca', () {
    Member named(String name) => Member(
      id: name,
      displayName: name,
      role: ClubRole.giocatore,
      joinedAt: _tonight,
    );
    expect(
      missingAnswersText([named('Luca')]),
      'Presenze di stasera: manca Luca.\n'
      'Rispondi nell\'app entro le 18:30.',
    );
    expect(
      missingAnswersText([named('Luca'), named('Andrea'), named('Paolo')]),
      'Presenze di stasera: mancano Luca, Andrea e Paolo.\n'
      'Rispondete nell\'app entro le 18:30.',
    );
  });
}
