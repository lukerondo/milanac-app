import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/direttivo/direttivo_todo.dart';
import 'package:milanac/features/risultati/event_results.dart';
import 'package:milanac/features/risultati/match.dart';
import 'package:milanac/features/risultati/matches_repository.dart';
import 'package:milanac/features/risultati/result_poster.dart';
import 'package:milanac/shared/editor_sheet.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

ClubEvent _event(
  String id,
  String title, {
  EventType type = EventType.torneo,
  Team? team = Team.milanac,
  DateTime? at,
}) => ClubEvent(
  id: id,
  type: type,
  title: title,
  startsAt: at ?? DateTime.utc(2026, 12, 21, 21, 30),
  team: team,
);

ClubMatch _match(
  String id,
  String opponent, {
  String? eventId,
  Team team = Team.milanac,
  DateTime? at,
  int? goals = 1,
}) => ClubMatch(
  id: id,
  kind: MatchKind.torneo,
  opponent: opponent,
  playedAt: at ?? DateTime.utc(2026, 12, 21, 21, 30),
  team: team,
  eventId: eventId,
  goalsFor: goals,
  goalsAgainst: goals,
);

/// La partita di lunedì 21 dicembre alle 21:30, nel calendario della demo.
Future<void> _save(ProviderContainer container, ClubEvent e) => container
    .read(eventsRepositoryProvider)
    .save(
      ClubEvent(
        id: '',
        type: e.type,
        title: e.title,
        startsAt: e.startsAt,
        team: e.team,
      ),
    );

Finder _score(String label) => find.widgetWithText(TextField, label);

String _text(WidgetTester tester, String label) =>
    tester.widget<TextField>(_score(label)).controller!.text;

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('Il risultato di ogni partita in calendario: collegato, o della stessa '
      'sera e squadra', () {
    final events = [
      _event('a', 'FVPA – 3ª giornata vs Real Prova'),
      _event(
        'b',
        'FVPA – 4ª giornata vs Lupi Grigi',
        at: DateTime.utc(2026, 12, 21, 22, 15),
      ),
      _event('c', 'Amichevole vs Real Brianza', team: Team.futuro),
      _event('d', 'Allenamento', type: EventType.allenamento),
    ];
    Map<String, String> of(List<ClubMatch> matches) => {
      for (final e in resultsByEvent(events, matches).entries)
        e.key: e.value.id,
    };
    expect(of([]), isEmpty);
    // Collegato: vale anche con un altro nome.
    expect(of([_match('1', 'Prova', eventId: 'b')]), {'b': '1'});
    // Scritti a mano: prima lo stesso avversario (maiuscole e punti non contano), poi in ordine.
    expect(of([_match('1', 'LUPI grigi')]), {'b': '1'});
    expect(of([_match('1', 'Lupi Grigi'), _match('2', 'Altri')]), {
      'a': '2',
      'b': '1',
    });
    // Un'altra squadra o un'altra sera non c'entrano.
    expect(of([_match('1', 'Real Brianza', team: Team.futuro)]), {'c': '1'});
    expect(
      of([_match('1', 'Real Prova', at: DateTime.utc(2026, 12, 22, 21, 30))]),
      isEmpty,
    );
    // Collegato a un altro evento: non copre questo.
    expect(
      resultsByEvent([events.first], [_match('1', 'Real Prova', eventId: 'x')]),
      isEmpty,
    );
    // Aperta senza punteggio e poi scritta due volte: conta quella giocata.
    expect(
      of([
        _match('1', 'Real Prova', eventId: 'a', goals: null),
        _match('2', 'Real Prova', eventId: 'a'),
      ]),
      {'a': '2'},
    );
  });

  testWidgets('Match Day: da venti minuti dopo l\'inizio il Direttivo scrive il '
      'risultato, già compilato', (tester) async {
    var now = italyAt(2026, 12, 21, 21, 45);
    final container = await startAppAt(tester, now, clock: () => now);
    await _save(
      container,
      _event('', 'FVPA Serie B – 3ª giornata vs Real Prova'),
    );
    await tester.pumpAndSettle();
    expect(find.text('IN CORSO'), findsOneWidget);
    expect(find.text('Inserisci il risultato'), findsNothing);
    expect(container.read(direttivoTodoProvider).results, isEmpty);

    now = italyAt(2026, 12, 21, 21, 50);
    await tester.pump(const Duration(seconds: 1));
    // "Chiama" resta: può mancare qualcuno per la seconda partita.
    expect(find.text('Chiama'), findsOneWidget);
    await _tapVisible(tester, find.text('Inserisci il risultato'));

    // Squadra, avversario, torneo, giornata e data sono quelli del calendario.
    expect(find.text('RISULTATO'), findsOneWidget);
    expect(find.text('MILANAC – Real Prova'), findsOneWidget);
    expect(find.text('FVPA Serie B – 3ª giornata'), findsWidgets);
    expect(find.text('Lunedì 21 dicembre 2026'), findsOneWidget);
    // Uscire senza aver scritto niente non chiede niente.
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    expect(find.text('Uscire senza salvare?'), findsNothing);
    expect(find.text('RISULTATO'), findsNothing);

    await _tapVisible(tester, find.text('Inserisci il risultato'));
    await tester.enterText(_score('MILANAC'), '3');
    await tester.enterText(_score('Avversari'), '1');
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Salva partita'));

    // La locandina da condividere.
    expect(find.text('PARTITA SALVATA'), findsOneWidget);
    expect(find.byType(ResultPoster), findsOneWidget);
    expect(find.text('Assegna le carte'), findsOneWidget);
    final saved = container
        .read(matchesProvider)
        .value!
        .firstWhere((m) => m.opponent == 'Real Prova');
    final event = container
        .read(eventsProvider)
        .value!
        .firstWhere((e) => e.title.contains('Real Prova'));
    expect(saved.eventId, event.id);
    expect(saved.team, Team.milanac);
    expect(saved.kind, MatchKind.torneo);
    expect(saved.competition, 'FVPA Serie B – 3ª giornata');
    expect(saved.tournamentId, 'tr1');
    expect(saved.playedAt, DateTime.utc(2026, 12, 21, 21, 30));

    // In Home il punteggio per tutti, e il pulsante non c'è più.
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('3 – 1'), findsWidgets);
    expect(find.text('Finale · Vittoria'), findsOneWidget);
    expect(find.text('Inserisci il risultato'), findsNothing);
    expect(find.text('IN CORSO'), findsNothing);
  });

  testWidgets('Dopo mezzanotte: la riga da fare apre il risultato della sera '
      'prima; a mano la data è quella della serata', (tester) async {
    final now = italyAt(2026, 12, 22, 0, 20);
    final container = await startAppAt(tester, now);
    await _save(
      container,
      _event('', 'FVPA Serie B – 3ª giornata vs Real Prova', team: Team.futuro),
    );
    await _save(
      container,
      _event(
        '',
        'Amichevole vs Lupi Grigi',
        type: EventType.amichevole,
        at: DateTime.utc(2026, 12, 18, 21, 30),
      ),
    );
    await goToSection(tester, 'Sala Direttivo');
    expect(find.text('Risultati da inserire'), findsOneWidget);
    expect(find.text('vs Real Prova, vs Lupi Grigi'), findsOneWidget);
    expect(container.read(direttivoTodoProvider).open, greaterThan(0));

    // La più recente è già scelta; l'altra è a un tocco.
    await _tapVisible(tester, find.text('Risultati da inserire'));
    expect(find.text('MILANAC FUTURO – Real Prova'), findsOneWidget);
    expect(find.text('Lunedì 21 dicembre 2026'), findsOneWidget);
    await tester.tap(find.textContaining('vs Lupi Grigi ·'));
    await tester.pumpAndSettle();
    expect(find.text('MILANAC – Lupi Grigi'), findsOneWidget);
    expect(find.text('Venerdì 18 dicembre 2026'), findsOneWidget);
    await tester.enterText(_score('MILANAC'), '2');
    await tester.enterText(_score('Avversari'), '2');
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Salva partita'));
    final saved = container
        .read(matchesProvider)
        .value!
        .firstWhere((m) => m.opponent == 'Lupi Grigi');
    expect(saved.kind, MatchKind.amichevole);
    expect(saved.playedAt, DateTime.utc(2026, 12, 18, 21, 30));
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('Risultato da inserire'), findsOneWidget);

    // Una partita che in calendario non c'è: alle 00:20 è ancora la serata di lunedì.
    await _tapVisible(tester, find.text('Risultato da inserire'));
    await tester.tap(find.text("Un'altra partita"));
    await tester.pumpAndSettle();
    expect(_text(tester, 'Avversario'), isEmpty);
    expect(find.text('lunedì 21 dicembre 2026'), findsOneWidget);
  });

  testWidgets(
    'Partita di tutto il club: chiede quale squadra ha giocato; senza '
    '"vs" nel titolo l\'avversario si scrive',
    (tester) async {
      final now = italyAt(2026, 12, 21, 22, 30);
      final container = await startAppAt(tester, now);
      await _save(container, _event('', 'Finale di coppa', team: null));
      await goToSection(tester, 'Calendario');
      await scrollAndTap(tester, find.text('Finale di coppa'));
      await tester.tap(find.text('Inserisci il risultato'));
      await tester.pumpAndSettle();
      expect(find.text('PER QUALE SQUADRA?'), findsOneWidget);
      expect(_text(tester, 'Avversario'), isEmpty);
      expect(find.text('In calendario: Finale di coppa'), findsOneWidget);

      await tester.enterText(_score('Avversario'), 'Real Prova');
      await tester.enterText(_score('Noi'), '0');
      await tester.enterText(_score('Avversari'), '0');
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Salva partita'));
      expect(find.text('Scegli la squadra che ha giocato.'), findsOneWidget);
      await _tapVisible(
        tester,
        find.descendant(
          of: find.byType(EditorSheet),
          matching: find.text('FUTURO'),
        ),
      );
      expect(find.text('Scegli la squadra che ha giocato.'), findsNothing);
      await _tapVisible(tester, find.text('Salva partita'));
      expect(find.text('PARTITA SALVATA'), findsOneWidget);
      final saved = container.read(matchesProvider).value!.first;
      expect(saved.team, Team.futuro);
      expect(saved.opponent, 'Real Prova');

      // Dal dettaglio dell'evento ora si apre la partita.
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finale di coppa'));
      await tester.pumpAndSettle();
      expect(find.text('Risultato: 0 – 0'), findsOneWidget);
      expect(find.text('Inserisci il risultato'), findsNothing);
    },
  );

  testWidgets('Un secondo risultato della stessa partita: prima chiede', (
    tester,
  ) async {
    final now = italyAt(2026, 12, 21, 22, 30);
    final container = await startAppAt(tester, now);
    await container
        .read(matchesRepositoryProvider)
        .save(_match('', 'Real Prova'));
    await goToSection(tester, 'Risultati');
    await tester.tap(find.text('Nuova partita'));
    await tester.pumpAndSettle();
    await tester.enterText(_score('Avversario'), 'real prova');
    await tester.enterText(_score('MILANAC'), '2');
    await tester.enterText(_score('Avversari'), '1');
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Salva partita'));
    expect(
      find.text("C'è già un risultato per questa partita"),
      findsOneWidget,
    );
    await tester.tap(find.text('Torna al modulo'));
    await tester.pumpAndSettle();
    int count() => container
        .read(matchesProvider)
        .value!
        .where((m) => m.opponent.toLowerCase() == 'real prova')
        .length;
    expect(count(), 1);
    await _tapVisible(tester, find.text('Salva partita'));
    await tester.tap(find.text('Aggiungi'));
    await tester.pumpAndSettle();
    expect(count(), 2);
  });
}
