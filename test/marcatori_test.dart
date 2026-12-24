import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/carta/card_stats.dart';
import 'package:milanac/features/formazione/formation_repository.dart';
import 'package:milanac/features/formazione/modules.dart';
import 'package:milanac/features/risultati/goals_editor.dart';
import 'package:milanac/features/risultati/match.dart';
import 'package:milanac/features/risultati/matches_repository.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

Member _player(
  String id,
  String name, {
  String? gamertag,
  int? number,
  String? position,
  Set<Team> teams = const {Team.milanac},
  bool active = true,
}) => Member(
  id: id,
  displayName: name,
  gamertag: gamertag,
  shirtNumber: number,
  fieldPosition: position,
  teams: teams,
  active: active,
  role: ClubRole.giocatore,
  joinedAt: DateTime(2025),
);

ClubMatch _match(String scorers, Map<String, String?>? ids) => ClubMatch(
  id: 'x',
  kind: MatchKind.torneo,
  opponent: 'Real Prova',
  playedAt: DateTime.utc(2026, 12, 21, 21, 30),
  goalsFor: 3,
  goalsAgainst: 0,
  scorers: scorers,
  scorerIds: ids,
);

/// La formazione del MILANAC pubblicata il 21 dicembre, con Neri (p4) in porta.
class _Published extends DemoFormationRepository {
  @override
  Future<Formation> loadCurrent(Team team) async => Formation(
    id: 'f',
    team: team,
    players: const {0: 'p4', 9: 'p2'},
    publishedAt: italyAt(2026, 12, 21, 18),
    publishedPlayers: const {0: 'p4', 9: 'p2'},
  );
}

Finder _field(String label) => find.widgetWithText(TextField, label);
Finder _scorer(String name) => find.widgetWithText(ActionChip, name);

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Nuova partita contro Real Prova vinta [goals] a zero.
Future<void> _newMatch(WidgetTester tester, String goals) async {
  await goToSection(tester, 'Risultati');
  await tester.tap(find.text('Nuova partita'));
  await tester.pumpAndSettle();
  await tester.enterText(_field('Avversario'), 'Real Prova');
  await tester.enterText(_field('MILANAC'), goals);
  await tester.enterText(_field('Avversari'), '0');
  await tester.pumpAndSettle();
}

ClubMatch _saved(ProviderContainer container) => container
    .read(matchesProvider)
    .value!
    .firstWhere((m) => m.opponent == 'Real Prova');

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('Gol legati al giocatore: restano suoi se cambia nome o squadra o se '
      'esce dal club', () {
    final roster = [
      _player('m', 'Il Bomber', teams: {Team.futuro}),
      _player('l', 'Rossi'), // un altro Rossi, arrivato dopo
      _player('v', 'Paolo Verdi', active: false),
    ];
    final match = _match('Rossi (2), Verdi', {'rossi': 'm', 'verdi': 'v'});
    expect(matchGoals(match, roster), {'m': 2, 'v': 1});
    expect(goalsOf(roster[0], [match], roster), 2);
    expect(goalsOf(roster[1], [match], roster), 0);
    // Anche la carta li conta, pur giocando ora nell'altra squadra.
    CardStats stats(Member m) => CardStats.of(
      m,
      roster: roster,
      matches: [match],
      attendance: const [],
      now: DateTime(2026, 12, 22),
    );
    expect(stats(roster[0]).goals, 2);
    // Si mostrano con il nome di oggi.
    expect(
      [
        for (final (name, goals, _) in scorerLines(match, roster))
          (name, goals),
      ],
      [('Il Bomber', 2), ('Paolo Verdi', 1)],
    );
    // Prima della 0048: i nomi si cercano nella rosa di oggi.
    expect(matchGoals(_match('Rossi (2), Verdi', null), roster), {'l': 2});
  });

  test('Chi si iscrive all\'app dopo la partita ritrova i suoi gol; l\'ospite '
      'confermato resta un ospite', () {
    final match = _match('Rossi, Verdone (2), Ospite', {
      'rossi': 'm',
      'ospite': null,
    });
    final before = [_player('m', 'Marco Rossi')];
    expect(unknownScorers(match, before), ['Verdone']);
    final after = [
      ...before,
      _player('v', 'Carlo Verdone'),
      _player('o', 'Luca Ospite'),
    ];
    expect(matchGoals(match, after), {'m': 1, 'v': 2});
    expect(unknownScorers(match, after), isEmpty);
  });

  test('Nomi non riconosciuti: né gli autogol né gli ospiti confermati', () {
    final roster = [
      _player('m', 'Marco Rossi'),
      _player('f', 'Paolo Verdi', teams: {Team.futuro}),
    ];
    const scorers = 'Rossi, Verdi, Bianki, Autogol, Autorete Lupi, Ospite';
    expect(unknownScorers(_match(scorers, null), roster), [
      'Verdi',
      'Bianki',
      'Ospite',
    ]);
    expect(
      unknownScorers(_match(scorers, {'rossi': 'm', 'ospite': null}), roster),
      ['Verdi', 'Bianki'],
    );
  });

  test('Come si scrive un marcatore: si rilegge sempre lo stesso', () {
    for (final names in [
      ['Rossi', 'Bianchi', 'Rossi'],
      ['Alex 10'], // un numero in fondo non sono i gol
      ['Alex2', 'Alex2'],
      ['Rossi (C)'],
    ]) {
      expect(
        scorerPerGoal(writeScorers(names)),
        unorderedEquals(names),
        reason: '$names',
      );
    }
    expect(writeScorers(['Rossi', 'Bianchi', 'Rossi']), 'Rossi (2), Bianchi');
    expect(writeScorers(const []), isNull);

    final rossi = _player('a', 'Marco Rossi', gamertag: 'Diavolo_9');
    final twin = _player('b', 'Marco Rossi', number: 7);
    expect(scorerName(rossi, [rossi]), 'Marco Rossi');
    // Omonimi: il gamertag, o il numero di maglia.
    expect(scorerName(rossi, [rossi, twin]), 'Diavolo_9');
    expect(scorerName(twin, [rossi, twin]), 'Marco Rossi #7');
    expect(
      scorerName(_player('c', 'Rossi, Marco'), []),
      startsWith('Rossi Marco'),
    );
  });

  test('Pulsanti: prima chi è in formazione quella sera, dall\'attacco', () {
    final players = [
      _player('por', 'Neri', position: 'POR'),
      _player('att', 'Rossi', position: 'ATT'),
      _player('dc', 'Bianchi', position: 'DC'),
      _player('cc', 'Verdi', position: 'CC'),
      _player('ala', 'Gialli', position: 'AD'),
      _player('terzino', 'Blu', position: 'TS'),
      _player('boh', 'Alfa'),
    ];
    List<String> of(Map<int, String> eleven) => [
      for (final m in scorerChoices(players, eleven)) m.id,
    ];
    const others = ['att', 'ala', 'cc', 'terzino', 'dc', 'por', 'boh'];
    expect(of(const {}), others);
    expect(of({0: 'por', 5: 'dc'}), [
      'dc',
      'por',
      ...others.where((id) => id != 'dc' && id != 'por'),
    ]);
  });

  test('Server senza la colonna dei marcatori: si salva il resto, minuti '
      'compresi', () async {
    final sent = <Set<String>>[];
    Future<String> server(Map<String, dynamic> map, Set<String> old) async {
      sent.add(map.keys.toSet());
      for (final c in ['scorer_ids', 'timeline']) {
        if (map.containsKey(c) && old.contains(c)) {
          throw PostgrestException(
            message:
                "Could not find the '$c' column of 'matches' in the schema cache",
            code: 'PGRST204',
          );
        }
      }
      return 'id';
    }

    Map<String, dynamic> map() => {
      'opponent': 'x',
      'timeline': [],
      'scorer_ids': {},
    };
    expect(await writeMatch(map(), (m) => server(m, {'scorer_ids'})), (
      'id',
      false,
    ));
    expect(sent.last, {'opponent', 'timeline'});
    expect(
      await writeMatch(map(), (m) => server(m, {'scorer_ids', 'timeline'})),
      ('id', true),
    );
    expect(sent.last, {'opponent'});
    // Un'altra colonna che manca non si nasconde.
    await expectLater(
      writeMatch(
        map(),
        (_) => throw const PostgrestException(
          message: "Could not find the 'team' column",
          code: 'PGRST204',
        ),
      ),
      throwsA(isA<PostgrestException>()),
    );
  });

  testWidgets('Marcatori con un tocco: contatore, X senza spostare i minuti, '
      'giocatori salvati', (tester) async {
    final container = await startAppAt(tester, italyAt(2026, 12, 21, 23));
    await _newMatch(tester, '3');
    expect(find.text('0 di 3 gol assegnati'), findsOneWidget);
    // Solo chi gioca nel MILANAC: Verdi è del FUTURO.
    expect(_scorer('Verdi'), findsNothing);
    await _tapVisible(tester, _scorer('Rossi'));
    await _tapVisible(tester, _scorer('Bianchi'));
    expect(find.text('2 di 3 gol assegnati'), findsOneWidget);
    expect(find.text('Chi ha segnato?'), findsOneWidget);
    await _tapVisible(tester, _scorer('Rossi ×1'));
    expect(find.text('3 di 3 gol assegnati'), findsOneWidget);
    // Tutti assegnati: i pulsanti non servono più.
    expect(find.byType(ActionChip), findsNothing);
    for (final (i, minute) in ['10', '20', '30'].indexed) {
      await tester.ensureVisible(find.byKey(Key('minuto-noi-$i')));
      await tester.enterText(find.byKey(Key('minuto-noi-$i')), minute);
    }
    // Il gol al 20' non era di Bianchi ma di Neri: gli altri minuti restano dove sono.
    await _tapVisible(tester, find.byTooltip('Togli Luca Bianchi'));
    expect(find.text('2 di 3 gol assegnati'), findsOneWidget);
    await _tapVisible(tester, _scorer('Neri'));
    await _tapVisible(tester, find.text('Salva partita'));

    final m = _saved(container);
    expect(m.scorers, 'Marco Rossi (2), Andrea Neri');
    expect(m.scorerIds, {'marco rossi': 'p2', 'andrea neri': 'p4'});
    expect(m.timeline, const [
      MatchGoal(minute: 10, ours: true, scorer: 'Marco Rossi'),
      MatchGoal(minute: 20, ours: true, scorer: 'Andrea Neri'),
      MatchGoal(minute: 30, ours: true, scorer: 'Marco Rossi'),
    ]);

    // Cambia nome sulla carta: i gol restano i suoi.
    int goals() {
      final roster = container.read(rosaProvider).value!;
      return goalsOf(roster.firstWhere((x) => x.id == 'p2'), [
        _saved(container),
      ], roster);
    }

    expect(goals(), 2);
    final rossi = container
        .read(rosaProvider)
        .value!
        .firstWhere((x) => x.id == 'p2');
    await container
        .read(rosaRepositoryProvider)
        .save(rossi.copyWith(displayName: 'Il Diavolo'));
    await tester.pumpAndSettle();
    expect(goals(), 2);
  });

  testWidgets(
    'Tolto un marcatore e poi abbassato il punteggio, gli altri minuti '
    'restano',
    (tester) async {
      final container = await startAppAt(tester, italyAt(2026, 12, 21, 23));
      await _newMatch(tester, '3');
      for (final name in ['Rossi', 'Neri', 'Bianchi']) {
        await _tapVisible(tester, _scorer(name));
      }
      for (final (i, minute) in ['10', '30', '70'].indexed) {
        await tester.ensureVisible(find.byKey(Key('minuto-noi-$i')));
        await tester.enterText(find.byKey(Key('minuto-noi-$i')), minute);
      }
      await _tapVisible(tester, find.byTooltip('Togli Andrea Neri'));
      await tester.ensureVisible(_field('MILANAC'));
      await tester.enterText(_field('MILANAC'), '2');
      await tester.pumpAndSettle();
      // La riga rimasta senza nome se ne va.
      expect(find.byKey(const Key('minuto-noi-2')), findsNothing);
      await _tapVisible(tester, find.text('Salva partita'));
      expect(_saved(container).timeline, const [
        MatchGoal(minute: 10, ours: true, scorer: 'Marco Rossi'),
        MatchGoal(minute: 70, ours: true, scorer: 'Luca Bianchi'),
      ]);
    },
  );

  testWidgets('Tolto un nome a punteggio abbassato resta il suo minuto, non '
      'quello della riga nascosta', (tester) async {
    final container = await startAppAt(tester, italyAt(2026, 12, 21, 23));
    await _newMatch(tester, '3');
    for (final name in ['Rossi', 'Neri', 'Bianchi']) {
      await _tapVisible(tester, _scorer(name));
    }
    for (final (i, minute) in ['10', '30', '70'].indexed) {
      await tester.ensureVisible(find.byKey(Key('minuto-noi-$i')));
      await tester.enterText(find.byKey(Key('minuto-noi-$i')), minute);
    }
    await _tapVisible(tester, find.byTooltip('Togli Andrea Neri'));
    await tester.ensureVisible(_field('MILANAC'));
    await tester.enterText(_field('MILANAC'), '2');
    await tester.pumpAndSettle();
    // Il gol al 70' era di Neri, non di Bianchi.
    await _tapVisible(tester, find.byTooltip('Togli Luca Bianchi'));
    await _tapVisible(tester, _scorer('Neri'));
    await _tapVisible(tester, find.text('Salva partita'));
    expect(_saved(container).timeline, const [
      MatchGoal(minute: 10, ours: true, scorer: 'Marco Rossi'),
      MatchGoal(minute: 70, ours: true, scorer: 'Andrea Neri'),
    ]);
  });

  testWidgets('Un nome fuori rosa o gol che non tornano: avvisa prima di '
      'salvare; confermato, non lo segnala più', (tester) async {
    final container = await startAppAt(tester, italyAt(2026, 12, 21, 23));
    await _newMatch(tester, '3');
    await _tapVisible(tester, _scorer('Autogol'));
    // Uno del club scritto a mano si riconosce, anche dell'altra squadra.
    for (final name in ['paolo verdi', 'Bianki']) {
      await _tapVisible(tester, _scorer('Altro nome'));
      await tester.enterText(_field('Nome'), name);
      await tester.tap(find.widgetWithText(FilledButton, 'Aggiungi'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Paolo Verdi'), findsOneWidget);
    expect(find.text('Non è in rosa'), findsOneWidget);
    // Il risultato corretto in 2 – 0: i nomi sono uno di troppo, ma restano.
    await tester.ensureVisible(_field('MILANAC'));
    await tester.enterText(_field('MILANAC'), '2');
    await tester.pumpAndSettle();
    expect(find.text('3 nomi per 2 gol'), findsOneWidget);

    await _tapVisible(tester, find.text('Salva partita'));
    expect(find.text('Controlla i marcatori'), findsOneWidget);
    expect(find.textContaining('I marcatori sono 3, i gol 2.'), findsOneWidget);
    expect(find.textContaining('«Bianki» non è in rosa'), findsOneWidget);
    await tester.tap(find.text('Torna al modulo'));
    await tester.pumpAndSettle();
    expect(find.text('PARTITA SALVATA'), findsNothing);

    await tester.ensureVisible(_field('MILANAC'));
    await tester.enterText(_field('MILANAC'), '3');
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Salva partita'));
    await tester.tap(find.text('Salva lo stesso'));
    await tester.pumpAndSettle();
    final m = _saved(container);
    expect(m.scorers, 'Autogol, Paolo Verdi, Bianki');
    expect(m.scorerIds, {'paolo verdi': 'p6', 'bianki': null});
    expect(unknownScorers(m, container.read(rosaProvider).value!), isEmpty);
  });

  testWidgets(
    'Marcatore non riconosciuto: nella partita il Direttivo lo vede e '
    'lo corregge',
    (tester) async {
      final container = await startAppAt(tester, italyAt(2026, 12, 21, 23));
      await container
          .read(matchesRepositoryProvider)
          .save(_match('Rossi (2), Bianki', {'rossi': 'p2'}));
      await goToPath(tester, '/partita/x');
      expect(find.text('1 marcatore non riconosciuto'), findsOneWidget);
      await tester.tap(find.text('Correggi'));
      await tester.pumpAndSettle();
      // La partita si conosce già: si va dritti ai marcatori.
      expect(find.text('MODIFICA PARTITA'), findsOneWidget);
      expect(_field('Avversario'), findsNothing);
      await _tapVisible(tester, find.byTooltip('Togli Bianki'));
      await _tapVisible(tester, _scorer('Bianchi'));
      await _tapVisible(tester, find.text('Salva partita'));
      final m = container
          .read(matchesProvider)
          .value!
          .firstWhere((m) => m.id == 'x');
      // Rossi resta scritto com'era.
      expect(m.scorers, 'Rossi (2), Luca Bianchi');
      expect(m.scorerIds, {'rossi': 'p2', 'luca bianchi': 'p3'});
      expect(find.text('1 marcatore non riconosciuto'), findsNothing);
      expect(find.text('Partita salvata.'), findsOneWidget);
      // Una correzione non è un risultato nuovo: niente locandina.
      expect(find.text('PARTITA SALVATA'), findsNothing);
    },
  );

  testWidgets('Portiere: quello della formazione pubblicata quella sera, con il '
      'suo nome; per un\'altra sera si sceglie', (tester) async {
    final container = await startAppAt(
      tester,
      italyAt(2026, 12, 21, 23),
      overrides: [formationRepositoryProvider.overrideWithValue(_Published())],
    );
    await _newMatch(tester, '1');
    expect(find.text('Andrea Neri (POR)'), findsOneWidget);
    expect(
      find.text('Dalla formazione pubblicata quella sera'),
      findsOneWidget,
    );
    await _tapVisible(tester, _scorer('Rossi'));
    await _tapVisible(tester, find.text('Salva partita'));
    expect(_saved(container).goalkeeperId, 'p4');
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();

    // Riaprendola, "Nessuno" non si può scegliere: il server rimetterebbe lui.
    await goToPath(tester, '/partita/${_saved(container).id}');
    await tester.tap(find.byTooltip('Altre azioni'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modifica partita'));
    await tester.pumpAndSettle();
    expect(find.text('Andrea Neri (POR)'), findsOneWidget);
    expect(find.text('Nessuno', skipOffstage: false), findsNothing);
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    await goToPath(tester, '/partite?scheda=risultati');

    // Il giorno prima non c'era quella formazione.
    await tester.tap(find.text('Nuova partita'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('lunedì 21 dicembre 2026'));
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Andrea Neri (POR)'), findsNothing);
    expect(find.text('Nessuno'), findsWidgets);
  });
}
