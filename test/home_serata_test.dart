import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/router.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/home/closing_pill.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

/// Andrea Neri, nella rosa della demo, gioca in tutte e due le squadre.
const _inBothTeams = Profile(
  id: 'p4',
  displayName: 'Andrea Neri',
  role: ClubRole.giocatore,
  registrationCompleted: true,
  teams: {Team.milanac, Team.futuro},
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('quanto manca alla chiusura, in poche parole', () {
    String closes(int h, int m, [int s = 0]) =>
        closesIn(Duration(hours: h, minutes: m, seconds: s));
    expect(closes(3, 0), 'Chiude tra 3 ore');
    expect(closes(2, 5), 'Chiude tra 2 h 05');
    expect(closes(1, 0), 'Chiude tra 1 ora');
    expect(closes(0, 59, 30), 'Chiude tra 1 ora');
    expect(closes(0, 5), 'Chiude tra 5 min');
    expect(closes(0, 0, 10), 'Chiude tra 1 min');
  });

  testWidgets('"Chiude tra…" nelle ultime tre ore, finché non si risponde', (
    tester,
  ) async {
    var now = italyAt(2026, 10, 12, 15, 29);
    await startAppAt(tester, now, clock: () => now);
    expect(find.textContaining('Chiude tra'), findsNothing);

    // La Home resta aperta: la scritta arriva e scende da sola.
    now = italyAt(2026, 10, 12, 17);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Chiude tra 1 h 30'), findsOneWidget);
    now = italyAt(2026, 10, 12, 17, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Chiude tra 1 h 29'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Presente'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chiude tra'), findsNothing);
  });

  testWidgets('dopo le 18:30 non c\'è più niente che chiude', (tester) async {
    await startAppAt(tester, italyAt(2026, 10, 12, 18, 30));
    expect(find.textContaining('Chiude tra'), findsNothing);
  });

  testWidgets('la prossima partita chiede "Ci sei?" e poi mostra la risposta', (
    tester,
  ) async {
    // Lunedì 12: nella demo si gioca mercoledì 14.
    final container = await startAppAt(tester, italyAt(2026, 10, 12, 12));
    final button = find.text('Ci sei?');
    await tester.scrollUntilVisible(
      button,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      container
          .read(routerProvider)
          .routeInformationProvider
          .value
          .uri
          .toString(),
      '/presenze?giorno=2026-10-14',
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'Presente'));
    await tester.pumpAndSettle();

    await goToSection(tester, 'Home');
    expect(button, findsNothing);
    expect(
      find.widgetWithText(FilledButton, 'La tua risposta: Presente'),
      findsOneWidget,
    );
  });

  testWidgets('chi gioca in due squadre trova la partita del Futuro, non '
      '"Riposo"', (tester) async {
    // Venerdì 16: sabato gioca solo il Futuro.
    final container = await startAppAt(
      tester,
      italyAt(2026, 10, 16, 12),
      overrides: [
        profileProvider.overrideWith((ref) => Stream.value(_inBothTeams)),
      ],
    );
    await container
        .read(eventsRepositoryProvider)
        .save(
          ClubEvent(
            id: '',
            type: EventType.amichevole,
            title: 'Amichevole vs Rapid Virtuale',
            team: Team.futuro,
            startsAt: DateTime.utc(2026, 10, 17, 21, 30),
          ),
        );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Ci sei?'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ci sei?'));
    await tester.pumpAndSettle();
    expect(find.text('RIPOSO'), findsNothing);
    expect(find.textContaining('SABATO 17 OTTOBRE'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Presente'), findsOneWidget);
  });

  testWidgets(
    'chi gioca in due squadre, la sera in cui il Futuro ha la partita: '
    'Presenze apre su quella, come la Home',
    (tester) async {
      // Giovedì 15: il MILANAC ha solo l'allenamento.
      final container = await startAppAt(
        tester,
        italyAt(2026, 10, 15, 17),
        overrides: [
          profileProvider.overrideWith((ref) => Stream.value(_inBothTeams)),
        ],
      );
      await container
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
      await tester.pumpAndSettle();
      await goToSection(tester, 'Presenze');
      expect(find.textContaining('Rapid Virtuale'), findsWidgets);
      // Il ritardo si conta dall'inizio della partita, non dell'allenamento.
      await tester.tap(find.widgetWithText(OutlinedButton, 'In ritardo'));
      await tester.pumpAndSettle();
      expect(find.text('23:00'), findsOneWidget);
      expect(find.text('22:00'), findsNothing);
    },
  );
}
