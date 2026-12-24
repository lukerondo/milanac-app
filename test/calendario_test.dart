import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/calendario_page.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/risultati/match.dart';
import 'package:milanac/features/risultati/matches_repository.dart';
import 'package:milanac/features/risultati/opponent_crest.dart';
import 'package:milanac/features/risultati/risultati_page.dart';
import 'package:milanac/shared/ui.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

/// Come lo stream del server senza `ascending: true`: gli eventi arrivano dal più lontano.
class _FarthestFirst extends DemoEventsRepository {
  _FarthestFirst({super.now});

  @override
  Stream<List<ClubEvent>> watchAll() =>
      super.watchAll().map((events) => events.reversed.toList());
}

ClubEvent _event(String title, DateTime startsAt) => ClubEvent(
  id: title,
  type: EventType.amichevole,
  title: title,
  startsAt: startsAt,
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('prossimi appuntamenti: i cinque più vicini, in qualunque ordine '
      'arrivino', () {
    // Lunedì 12 ottobre 2026, 17:00 italiane.
    final now = italyAt(2026, 10, 12, 17);
    final farthestFirst = [
      for (var day = 30; day >= 13; day -= 3)
        _event('Il $day', DateTime.utc(2026, 10, day, 21, 30)),
      _event('Stasera', DateTime.utc(2026, 10, 12, 21, 30)),
      _event('Ieri', DateTime.utc(2026, 10, 11, 21, 30)),
    ];
    expect(
      [for (final e in upcomingEvents(farthestFirst, now)) e.title],
      ['Stasera', 'Il 15', 'Il 18', 'Il 21', 'Il 24'],
    );
    // Gli orari sono italiani: alle 21:45 di stasera l'evento delle 21:30 è passato.
    expect(
      upcomingEvents(farthestFirst, italyAt(2026, 10, 12, 21, 45)).first.title,
      'Il 15',
    );
  });

  testWidgets('Calendario: questa settimana e più avanti dal più vicino, anche '
      'se gli eventi arrivano dal più lontano', (tester) async {
    final now = italyAt(2026, 10, 12, 17);
    final events = _FarthestFirst(now: now);
    // Più avanti gli appuntamenti sono più di cinque: si vedono i cinque più vicini.
    for (final (title, startsAt) in [
      ('Amichevole lontana', DateTime.utc(2026, 11, 20, 21)),
      ('Finale', DateTime.utc(2026, 12, 20, 21)),
      ('Coppa di gennaio', DateTime.utc(2027, 1, 10, 21)),
      ('Coppa di febbraio', DateTime.utc(2027, 2, 10, 21)),
      ('Coppa di marzo', DateTime.utc(2027, 3, 10, 21)),
    ]) {
      await events.save(_event(title, startsAt));
    }
    await startAppAt(
      tester,
      now,
      overrides: [eventsRepositoryProvider.overrideWithValue(events)],
    );
    // Schermo alto: tutta la lista resta costruita.
    tester.view.physicalSize = const Size(1080, 7200);
    await tester.pumpAndSettle();
    await goToSection(tester, 'Calendario');
    final page = find.byType(CalendarioPage);
    Finder inPage(Finder f) => find.descendant(of: page, matching: f);
    expect(
      inPage(
        find.text(
          'Dal lunedì al venerdì allenamento, 21:30–23:30; sabato e domenica '
          'si gioca solo con un evento. Qui trovi solo ciò che cambia.',
        ),
      ),
      findsOneWidget,
    );
    List<String> titles() => [
      for (final row in tester.widgetList<EventRow>(
        inPage(find.byType(EventRow)),
      ))
        row.event.title,
    ];

    await tester.tap(inPage(find.widgetWithText(FilterPill, 'Tutte')));
    await tester.pumpAndSettle();
    expect(titles(), [
      // Questa settimana.
      'FVPA – 3ª giornata vs Atletico Virtuale',
      'Allenamento schemi calci piazzati',
      'Amichevole vs Real Brianza',
      // Più avanti.
      'Riunione direttivo – mercato',
      'Amichevole lontana',
      'Finale',
      'Coppa di gennaio',
      'Coppa di febbraio',
    ]);
    // La partita ufficiale porta alla formazione.
    expect(inPage(find.text('Vedi formazione')), findsOneWidget);
    // La prossima partita è una locandina con gli stemmi, le altre sono righe.
    final posters = inPage(
      find.descendant(
        of: find.byType(EventRow),
        matching: find.byType(OpponentCrest),
      ),
    );
    expect(tester.widget<OpponentCrest>(posters).name, 'Atletico Virtuale');
    expect(inPage(find.text('MER 14 OTT')), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(
          'MILANAC contro Atletico Virtuale.*'
          'mercoledì 14 ottobre alle 21:30, FVPA – 3ª giornata',
          dotAll: true,
        ),
      ),
      findsOneWidget,
    );
    // Il promemoria sugli allenamenti sta sotto, non prima degli eventi.
    expect(
      tester
          .getTopLeft(inPage(find.textContaining('Dal lunedì al venerdì')))
          .dy,
      greaterThan(tester.getBottomLeft(inPage(find.byType(MatchRow)).last).dy),
    );

    // Solo il MILANAC: l'amichevole del Futuro non c'è.
    await tester.tap(inPage(find.widgetWithText(FilterPill, 'MILANAC')));
    await tester.pumpAndSettle();
    expect(titles(), isNot(contains('Amichevole vs Real Brianza')));
    expect(titles(), contains('Allenamento schemi calci piazzati'));
  });

  testWidgets(
    'Calendario: finita la partita di stasera, sulla locandina c\'è il '
    'risultato',
    (tester) async {
      // Mercoledì 14 ottobre, la sera della partita con l'Atletico Virtuale.
      var now = italyAt(2026, 10, 14, 17);
      final container = await startAppAt(
        tester,
        now,
        clock: () => now,
        overrides: [
          eventsRepositoryProvider.overrideWithValue(
            DemoEventsRepository(now: italyAt(2026, 10, 12, 17)),
          ),
        ],
      );
      await goToSection(tester, 'Calendario');
      final poster = find.byType(EventRow).first;
      Finder onPoster(String text) =>
          find.descendant(of: poster, matching: find.text(text));
      expect(onPoster('21:30'), findsOneWidget);

      now = italyAt(2026, 10, 14, 22, 15);
      await container
          .read(matchesRepositoryProvider)
          .save(
            ClubMatch(
              id: '',
              kind: MatchKind.torneo,
              opponent: 'Atletico Virtuale',
              playedAt: DateTime.utc(2026, 10, 14, 21, 30),
              goalsFor: 2,
              goalsAgainst: 1,
            ),
          );
      await tester.pumpAndSettle();
      expect(onPoster('21:30'), findsNothing);
      expect(onPoster('2 – 1'), findsOneWidget);
    },
  );

  testWidgets('"Tutti" degli ultimi risultati porta ai Risultati ogni volta, '
      'non solo la prima', (tester) async {
    await startAppAt(tester, italyAt(2026, 10, 12, 17));
    tester.view.physicalSize = const Size(1080, 7200);
    await tester.pumpAndSettle();
    await goToSection(tester, 'Calendario');
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.widgetWithText(TextButton, 'Tutti'));
      await tester.pumpAndSettle();
      expect(find.byType(RisultatiPage), findsOneWidget, reason: 'volta $i');
      // Di nuovo al Calendario con le schede in alto.
      await tester.tap(find.text('Calendario'));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarioPage), findsOneWidget);
    }
  });

  testWidgets('"Vedi formazione" apre la formazione della squadra della '
      'partita', (tester) async {
    final now = italyAt(2026, 10, 12, 17);
    final events = DemoEventsRepository(now: now);
    await events.save(
      ClubEvent(
        id: '',
        type: EventType.torneo,
        team: Team.futuro,
        title: 'Coppa Riserve – 1ª giornata',
        startsAt: DateTime.utc(2026, 10, 13, 21, 30),
      ),
    );
    await startAppAt(
      tester,
      now,
      overrides: [eventsRepositoryProvider.overrideWithValue(events)],
    );
    tester.view.physicalSize = const Size(1080, 7200);
    await tester.pumpAndSettle();
    await goToSection(tester, 'Calendario');
    await tester.tap(find.widgetWithText(FilterPill, 'Tutte'));
    await tester.pumpAndSettle();

    // La partita del Futuro: la sua formazione (chi la guarda è del MILANAC).
    final futuro = find.ancestor(
      of: find.text('Coppa Riserve – 1ª giornata'),
      matching: find.byType(EventRow),
    );
    await tester.tap(
      find.descendant(of: futuro, matching: find.text('Vedi formazione')),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('La formazione di MILANAC FUTURO non è ancora'),
      findsOneWidget,
    );

    // Quella di tutto il club: la formazione della squadra di chi la guarda.
    await tester.tap(find.byTooltip('Indietro'));
    await tester.pumpAndSettle();
    final club = find.ancestor(
      of: find.text('FVPA – 3ª giornata vs Atletico Virtuale'),
      matching: find.byType(EventRow),
    );
    await tester.tap(
      find.descendant(of: club, matching: find.text('Vedi formazione')),
    );
    await tester.pumpAndSettle();
    expect(find.text('FORMAZIONE'), findsOneWidget);
    expect(find.textContaining('MILANAC FUTURO'), findsNothing);
  });
}
