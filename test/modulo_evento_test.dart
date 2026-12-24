import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/event_editor.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/calendario/match_title.dart';
import 'package:milanac/shared/editor_sheet.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

ClubEvent _event(
  String title, {
  EventType type = EventType.torneo,
  Team? team = Team.milanac,
  DateTime? at,
  DateTime? createdAt,
}) => ClubEvent(
  id: 'x',
  type: type,
  title: title,
  startsAt: at ?? DateTime.utc(2026, 12, 28, 21, 30),
  team: team,
  location: 'PlayStation 5',
  partyCode: 'ABC-123',
  createdAt: createdAt,
);

/// Lunedì 21 dicembre 2026, 17:00 italiane.
final _now = italyAt(2026, 12, 21, 17);

Finder _field(String label) => find.widgetWithText(TextField, label);

String _text(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).controller!.text;

bool _selected(WidgetTester tester, String label) =>
    tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label)).selected;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _write(WidgetTester tester, String label, String text) async {
  await tester.enterText(_field(label), text);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  /// Apre un foglio sopra il Calendario; restituisce gli eventi della demo in quel momento.
  Future<List<ClubEvent> Function()> open(
    WidgetTester tester,
    Future<void> Function(BuildContext) sheet, {
    DateTime? now,
  }) async {
    final container = await startAppAt(tester, now ?? _now);
    await goToSection(tester, 'Calendario');
    sheet(tester.element(find.text('QUESTA SETTIMANA')));
    await tester.pumpAndSettle();
    return () => container.read(eventsProvider).requireValue;
  }

  ClubEvent added(List<ClubEvent> events) =>
      events.singleWhere((e) => e.id == 'e100');

  test('Titolo della partita: si compone e si rilegge uguale, anche con '
      'trattini e "vs" nel nome', () {
    for (final (tournament, matchday, opponent) in [
      ('FVPA Serie B', '4ª giornata', 'Real Prova'),
      ('FVPA Serie B', '', 'Real - Prova'),
      ('', 'semifinale', 'Alfa vs Beta'),
      ('Coppa Italia – Girone A', '2ª giornata', 'VS Milano'),
      ('', '', 'Real Prova'),
    ]) {
      final e = _event(
        MatchTitle(
          tournament: tournament,
          matchday: matchday,
          opponent: opponent,
        ).compose(EventType.torneo),
      );
      final read = MatchTitle.of(e)!;
      expect(
        (read.tournament, read.matchday, read.opponent),
        (tournament, matchday, opponent),
        reason: e.title,
      );
    }
    String title(MatchTitle t, EventType type) => t.compose(type);
    // Un numero da solo è la giornata; un'amichevole non ha torneo.
    const typed = MatchTitle(
      tournament: 'FVPA ',
      matchday: ' 4',
      opponent: 'Real  Prova ',
    );
    expect(title(typed, EventType.torneo), 'FVPA – 4ª giornata vs Real Prova');
    expect(title(typed, EventType.amichevole), 'Amichevole vs Real Prova');
    // Scritti in un altro modo: il titolo resta com'è.
    expect(MatchTitle.of(_event('Milanac - Real Prova ottavi')), isNull);
    expect(
      MatchTitle.of(
        _event('Memorial Rossi vs Lupi', type: EventType.amichevole),
      ),
      isNull,
    );
    // La copia: la giornata dopo, contro un'altra squadra.
    final next = MatchTitle.of(_event('FVPA – 9ª giornata vs Lupi'))!.next;
    expect(
      (next.tournament, next.matchday, next.opponent),
      ('FVPA', '10ª giornata', ''),
    );
    expect(MatchTitle.of(_event('FVPA – finale vs Lupi'))!.next.matchday, '');
  });

  testWidgets('Nuova partita: la squadra va scelta, il titolo si compone da '
      'solo e si vede prima di salvare', (tester) async {
    final events = await open(
      tester,
      (page) => showEventEditor(page, day: DateTime(2026, 12, 28)),
    );
    final before = events().length;
    // Nessuna squadra proposta, e una partita non è mai di tutto il club.
    expect(_selected(tester, 'MILANAC'), isFalse);
    expect(_selected(tester, 'FUTURO'), isFalse);
    expect(find.widgetWithText(ChoiceChip, 'Tutto il club'), findsNothing);
    expect(_field('Titolo'), findsNothing);

    await _tap(tester, find.text('Salva evento'));
    expect(find.text('Scegli la squadra che gioca.'), findsOneWidget);
    expect(events(), hasLength(before));

    await _tap(tester, find.widgetWithText(ChoiceChip, 'MILANAC'));
    expect(find.text('Scegli la squadra che gioca.'), findsNothing);
    // Ha un solo torneo in corso: è quello.
    expect(find.text('FVPA Serie B'), findsOneWidget);
    await _tap(tester, find.text('Salva evento'));
    expect(find.text("Inserisci il nome dell'avversario."), findsOneWidget);

    await _write(tester, 'Avversario', 'Real - Prova');
    await _write(tester, 'Giornata (facoltativa)', '4');
    expect(find.text('MILANAC – Real - Prova'), findsOneWidget);
    expect(find.text('FVPA Serie B – 4ª giornata'), findsOneWidget);
    expect(find.text('Lun 28 dic, 21:30'), findsOneWidget);
    await _tap(tester, find.text('Salva evento'));
    expect(find.byType(EditorSheet), findsNothing);

    final e = added(events());
    expect(e.title, 'FVPA Serie B – 4ª giornata vs Real - Prova');
    expect((e.team, e.type), (Team.milanac, EventType.torneo));
    expect(e.startsAt, DateTime.utc(2026, 12, 28, 21, 30));
  });

  testWidgets('Da partita ad allenamento e ritorno la squadra resta; il torneo '
      'segue la squadra, e "vs" sta solo prima dell\'avversario', (
    tester,
  ) async {
    final events = await open(tester, showEventEditor);
    // Un allenamento è di tutto il club, se non si sceglie.
    await _tap(tester, find.widgetWithText(ChoiceChip, 'Allenamento'));
    expect(_selected(tester, 'Tutto il club'), isTrue);
    await _tap(tester, find.widgetWithText(ChoiceChip, 'Partita ufficiale'));
    await _tap(tester, find.widgetWithText(ChoiceChip, 'FUTURO'));
    expect(find.text('Coppa Riserve'), findsOneWidget);
    await _tap(tester, find.widgetWithText(ChoiceChip, 'Riunione'));
    expect(_selected(tester, 'FUTURO'), isTrue);
    await _tap(tester, find.widgetWithText(ChoiceChip, 'Partita ufficiale'));
    expect(_selected(tester, 'FUTURO'), isTrue);
    expect(find.text('Coppa Riserve'), findsOneWidget);
    await _tap(tester, find.widgetWithText(ChoiceChip, 'MILANAC'));
    expect(find.text('Coppa Riserve'), findsNothing);
    expect(find.text('FVPA Serie B'), findsOneWidget);

    // Un torneo che non è nel menu si scrive.
    await _tap(tester, find.text('FVPA Serie B'));
    await tester.tap(find.text('Altro').last);
    await tester.pumpAndSettle();
    await _write(tester, 'Nome del torneo', 'Roma vs Milano Cup');
    await _write(tester, 'Avversario', 'Real Prova');
    await _tap(tester, find.text('Salva evento'));
    expect(find.textContaining('Togli «vs»'), findsOneWidget);
    await _write(tester, 'Nome del torneo', 'Derby Cup');
    await _tap(tester, find.text('Salva evento'));
    expect(added(events()).title, 'Derby Cup vs Real Prova');
  });

  testWidgets('Modifica: i campi si rileggono dal titolo; un titolo scritto in '
      'un altro modo resta libero', (tester) async {
    final events = await open(
      tester,
      (page) => showEventEditor(
        page,
        event: _event('FVPA – 3ª giornata vs Real Prova', team: null),
      ),
    );
    // "FVPA" non è un torneo del menu: resta scritto.
    expect(_text(tester, 'Torneo (facoltativo)'), 'FVPA');
    expect(_text(tester, 'Giornata (facoltativa)'), '3ª giornata');
    expect(_text(tester, 'Avversario'), 'Real Prova');
    // Senza squadra si legge, ma per salvarla va scelta.
    await _tap(tester, find.text('Salva evento'));
    expect(find.text('Scegli la squadra che gioca.'), findsOneWidget);
    await _tap(tester, find.widgetWithText(ChoiceChip, 'MILANAC'));
    expect(_text(tester, 'Nome del torneo'), 'FVPA');
    await _tap(tester, find.text('Salva evento'));
    ClubEvent saved() => events().singleWhere((e) => e.id == 'x');
    expect(saved().title, 'FVPA – 3ª giornata vs Real Prova');

    showEventEditor(
      tester.element(find.text('QUESTA SETTIMANA')),
      event: _event('Milanac - Real Prova ottavi'),
    );
    await tester.pumpAndSettle();
    expect(_field('Avversario'), findsNothing);
    expect(_text(tester, 'Titolo'), 'Milanac - Real Prova ottavi');
    await _write(tester, 'Titolo', 'Ottavi vs Real Prova');
    await _tap(tester, find.text('Salva evento'));
    expect(saved().title, 'Ottavi vs Real Prova');
  });

  testWidgets('Duplica: stessa squadra, torneo e ora, la settimana dopo; '
      'l\'avversario si scrive', (tester) async {
    final old = _event(
      'FVPA Serie B – 3ª giornata vs Real Prova',
      at: DateTime.utc(2026, 12, 7, 21, 45),
    );
    final events = await open(
      tester,
      (page) => showEventDetails(page, old, editable: true),
    );
    await _tap(tester, find.text('Duplica'));
    expect(find.text('NUOVO EVENTO'), findsOneWidget);
    expect(_text(tester, 'Avversario'), isEmpty);
    expect(_text(tester, 'Giornata (facoltativa)'), '4ª giornata');
    // Due lunedì fa: la copia va a stasera, il primo lunedì non passato.
    await _write(tester, 'Avversario', 'Lupi Grigi');
    expect(find.text('Lun 21 dic, 21:45'), findsOneWidget);
    await _tap(tester, find.text('Salva evento'));
    final e = added(events());
    expect(e.title, 'FVPA Serie B – 4ª giornata vs Lupi Grigi');
    expect((e.team, e.location), (Team.milanac, 'PlayStation 5'));
    expect(e.partyCode, isNull);

    // Una riunione si copia con il suo titolo, sette giorni dopo.
    showEventEditor(
      tester.element(find.text('QUESTA SETTIMANA')),
      copyOf: _event('Riunione – mercato', type: EventType.riunione),
    );
    await tester.pumpAndSettle();
    expect(_text(tester, 'Titolo'), 'Riunione – mercato');
    expect(find.text('lun 4 gen'), findsNothing);
    expect(find.text('4 gen 2027'), findsOneWidget);
  });

  testWidgets('Se la squadra gioca già quel giorno il modulo lo dice', (
    tester,
  ) async {
    // Mercoledì 23 c'è già FVPA – 3ª giornata, per tutto il club.
    await open(
      tester,
      (page) => showEventEditor(page, day: DateTime(2026, 12, 23)),
    );
    expect(find.textContaining('gioca già'), findsNothing);
    await _tap(tester, find.widgetWithText(ChoiceChip, 'MILANAC'));
    expect(
      find.text('MILANAC gioca già alle 21:30: vs Atletico Virtuale.'),
      findsOneWidget,
    );
  });

  testWidgets('Eliminare una partita: la conferma dice chi riceve l\'avviso', (
    tester,
  ) async {
    Future<void> ask(ClubEvent e) async {
      showEventDetails(
        tester.element(find.text('QUESTA SETTIMANA')),
        e,
        editable: true,
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Elimina'));
      expect(
        find.textContaining('Sparisce dal calendario di tutto il club.'),
        findsOneWidget,
      );
    }

    Future<void> close() async {
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(180, 30));
      await tester.pumpAndSettle();
    }

    final warning = find.textContaining("l'avviso che è annullata");
    await open(tester, (_) async {});
    await ask(_event('FVPA vs Real Prova'));
    expect(
      find.textContaining(
        "I giocatori di MILANAC ricevono l'avviso che è annullata.",
      ),
      findsOneWidget,
    );
    await close();
    await ask(_event('FVPA vs Real Prova', team: null));
    expect(find.textContaining('Tutto il club riceve'), findsOneWidget);
    await close();
    // Come sul server: non per le partite passate, per il resto, né per quelle appena scritte.
    for (final e in [
      _event('FVPA vs Lupi', at: DateTime.utc(2026, 12, 14, 21, 30)),
      _event('Allenamento', type: EventType.allenamento),
      _event(
        'FVPA vs Lupi',
        createdAt: _now.subtract(const Duration(minutes: 9)),
      ),
    ]) {
      await ask(e);
      expect(warning, findsNothing, reason: e.title);
      await close();
    }
  });

  testWidgets('Match Day senza avversario nel titolo: niente "VS" inventato', (
    tester,
  ) async {
    final container = await startAppAt(tester, _now);
    await container
        .read(eventsRepositoryProvider)
        .save(
          ClubEvent(
            id: '',
            type: EventType.torneo,
            title: 'Milanac - Real Prova ottavi',
            team: Team.milanac,
            startsAt: DateTime.utc(2026, 12, 21, 21, 30),
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('MATCH DAY · MILANAC'), findsOneWidget);
    expect(find.text('MILANAC - REAL PROVA OTTAVI'), findsOneWidget);
    expect(find.text('VS'), findsNothing);
  });
}
