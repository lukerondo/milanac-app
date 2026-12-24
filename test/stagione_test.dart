import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/clock.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/carta/carta_page.dart';
import 'package:milanac/features/carta/mini_card.dart';
import 'package:milanac/features/carte/special_cards_repository.dart';
import 'package:milanac/features/risultati/match.dart';
import 'package:milanac/features/risultati/matches_repository.dart';
import 'package:milanac/features/risultati/season_page.dart';
import 'package:milanac/features/risultati/season_table.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';
import 'package:milanac/shared/ui.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

Member _player(
  String id,
  String name, {
  Set<Team> teams = const {Team.milanac},
  bool active = true,
}) => Member(
  id: id,
  displayName: name,
  teams: teams,
  active: active,
  role: ClubRole.giocatore,
  joinedAt: DateTime(2025),
);

var _n = 0;
ClubMatch _match(
  DateTime day, {
  String? scorers,
  Map<String, String?>? ids,
  String? keeper,
  int conceded = 1,
  Team team = Team.milanac,
  MatchKind kind = MatchKind.torneo,
  String? id,
}) => ClubMatch(
  id: id ?? 'x${_n++}',
  kind: kind,
  team: team,
  opponent: 'Real Prova',
  playedAt: day,
  goalsFor: 3,
  goalsAgainst: conceded,
  scorers: scorers,
  scorerIds: ids,
  goalkeeperId: keeper,
);

SpecialCard _card(
  String player,
  CardSpecial kind, {
  String? match,
  DateTime? from,
}) {
  final start = from ?? italyAt(2026, 11, 3, 23);
  return SpecialCard(
    id: 'c${_n++}',
    playerId: player,
    kind: kind,
    reparto: 'ATT',
    team: Team.milanac,
    matchId: match,
    startsAt: start,
    endsAt: start.add(const Duration(days: 7)),
  );
}

/// Le righe in breve: (id, posizione, numero).
List<(String, int, int)> _brief(List<SeasonRow> rows) => [
  for (final r in rows) (r.member.id, r.rank, r.value),
];

final _now = italyAt(2026, 12, 21, 17);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('Marcatori: ognuno i suoi gol, anche con lo stesso nome, in due squadre '
      'o con un nome nuovo', () {
    final roster = [
      _player('m', 'Rossi'),
      _player('l', 'Rossi'),
      _player('d', 'Neri', teams: {...Team.values}),
      _player('b', 'Il Bomber'), // quando ha segnato si chiamava Verdi
      _player('x', 'Bianchi', active: false),
    ];
    final november = DateTime.utc(2026, 11, 3, 21, 30);
    final matches = [
      _match(
        november,
        scorers: 'Rossi 2, Verdi, Bianchi 5, Autogol',
        ids: {'rossi': 'm', 'verdi': 'b', 'bianchi': 'x'},
      ),
      _match(
        november,
        scorers: 'Rossi, Neri',
        ids: {'rossi': 'l', 'neri': 'd'},
      ),
      _match(
        november,
        team: Team.futuro,
        kind: MatchKind.amichevole,
        scorers: 'Neri 2',
        ids: {'neri': 'd'},
      ),
      // Da giocare: non conta.
      ClubMatch(
        id: 'futura',
        kind: MatchKind.torneo,
        opponent: 'Real Prova',
        playedAt: november,
        scorers: 'Rossi 9',
      ),
    ];
    SeasonTable table({Team? team, MatchKind? kind}) => SeasonTable(
      matches: matches,
      cards: const [],
      roster: roster,
      now: _now,
      team: team,
      kind: kind,
    );
    // Chi è uscito dal club non c'è. A pari gol la posizione è la stessa.
    expect(_brief(table().goals), [
      ('d', 1, 3),
      ('m', 2, 2),
      ('b', 3, 1),
      ('l', 3, 1),
    ]);
    expect(table().goals.first.note, 'in 2 partite');
    expect(table().goals.last.note, 'in 1 partita');
    // I filtri dei Risultati.
    expect(_brief(table(team: Team.futuro).goals), [('d', 1, 2)]);
    expect(_brief(table(kind: MatchKind.torneo).goals), [
      ('m', 1, 2),
      ('b', 2, 1),
      ('d', 2, 1),
      ('l', 2, 1),
    ]);
  });

  test('La stagione va da luglio a giugno, come nell\'Albo d\'oro', () {
    final roster = [_player('m', 'Rossi')];
    SeasonTable at(DateTime now) => SeasonTable(
      matches: [
        _match(DateTime.utc(2026, 6, 30, 23, 50), scorers: 'Rossi 4'),
        _match(DateTime.utc(2026, 7, 1, 21, 30), scorers: 'Rossi'),
      ],
      cards: const [],
      roster: roster,
      now: now,
    );
    expect(at(_now).season, '2026/27');
    expect(at(_now).goals.single.value, 1);
    // Un minuto dopo la mezzanotte italiana del 1° luglio è già la stagione nuova.
    final before = at(italyAt(2026, 6, 30, 23, 59));
    expect((before.season, before.goals.single.value), ('2025/26', 4));
    expect(at(italyAt(2026, 7, 1, 0, 1)).season, '2026/27');
  });

  test('Porte inviolate: del portiere scritto nella partita, senza gol '
      'subiti', () {
    final day = DateTime.utc(2026, 11, 3, 21, 30);
    final table = SeasonTable(
      matches: [
        _match(day, keeper: 'p', conceded: 0),
        _match(day, keeper: 'p', conceded: 0),
        _match(day, keeper: 'p'),
        _match(day, keeper: 'q', conceded: 2),
        // Nessuno in porta: non è di nessuno.
        _match(day, conceded: 0),
      ],
      cards: const [],
      roster: [_player('p', 'Neri'), _player('q', 'Verdi')],
      now: _now,
    );
    expect(_brief(table.cleanSheets), [('p', 1, 2)]);
    expect(table.cleanSheets.single.note, 'su 3 partite in porta');
  });

  test('Carte speciali: quelle delle partite mostrate; senza partita vale la '
      'data', () {
    final day = DateTime.utc(2026, 11, 3, 21, 30);
    final matches = [
      _match(day, id: 'torneo'),
      _match(day, id: 'amichevole', kind: MatchKind.amichevole),
      _match(DateTime.utc(2026, 5, 3, 21, 30), id: 'vecchia'),
    ];
    final cards = [
      _card('m', CardSpecial.neroOro, match: 'torneo'),
      _card('m', CardSpecial.neroOro, match: 'amichevole'),
      _card('m', CardSpecial.blu, match: 'torneo'),
      _card('n', CardSpecial.blu),
      _card('n', CardSpecial.blu, from: italyAt(2026, 5, 3, 23)),
      _card('n', CardSpecial.neroOro, match: 'vecchia'),
    ];
    SeasonTable table({MatchKind? kind}) => SeasonTable(
      matches: matches,
      cards: cards,
      roster: [_player('m', 'Rossi'), _player('n', 'Neri')],
      now: _now,
      kind: kind,
    );
    expect(_brief(table().specialCards), [('m', 1, 3), ('n', 2, 1)]);
    expect(table().specialCards.first.note, '2 nero/oro · 1 blu');
    expect(_brief(table(kind: MatchKind.torneo).specialCards), [('m', 1, 2)]);
  });

  testWidgets(
    'Dai Risultati alla stagione, con gli stessi filtri, e da lì alla '
    'carta e alle presenze',
    (tester) async {
      await startAppAt(tester, _now);
      // Schermo alto: tutta la pagina resta costruita.
      tester.view.physicalSize = const Size(1080, 4800);
      await tester.pumpAndSettle();
      await goToSection(tester, 'Risultati');
      // Nella demo: Rossi 2, Bianchi e Neri 1.
      expect(find.text('Capocannoniere: Marco Rossi, 2 gol'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilterPill, 'FUTURO'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I numeri della stagione'));
      await tester.pumpAndSettle();

      final page = find.byType(SeasonPage);
      Finder inPage(Finder f) => find.descendant(of: page, matching: f);
      expect(
        tester
            .widget<FilterPill>(
              inPage(find.widgetWithText(FilterPill, 'FUTURO')),
            )
            .selected,
        isTrue,
      );
      // Del Futuro ha segnato solo Neri: un elenco, niente podio.
      expect(inPage(find.byType(MiniCard)), findsNothing);
      expect(
        find.bySemanticsLabel('1º posto, Andrea Neri, 1 gol, in 1 partita'),
        findsOneWidget,
      );

      await tester.tap(inPage(find.widgetWithText(FilterPill, 'Tutte')));
      await tester.pumpAndSettle();
      expect(inPage(find.byType(MiniCard)), findsNWidgets(3));
      final first = find.bySemanticsLabel('1º posto, Marco Rossi, 2 gol');
      expect(first, findsOneWidget);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.byType(PlayerCardPage), findsOneWidget);
      await tester.tap(find.byType(BackButton).last);
      await tester.pumpAndSettle();

      // Le presenze sono già in classifica nella loro pagina.
      await tester.tap(inPage(find.text('Presenze')));
      await tester.pumpAndSettle();
      expect(page, findsNothing);
      expect(
        GoRouter.of(tester.element(find.byType(Scaffold).first))
            .routerDelegate
            .currentConfiguration
            .uri
            .toString(),
        '/presenze?scheda=statistiche',
      );
    },
  );

  testWidgets('Si vedono i primi dieci e la propria riga: nessun altro finisce '
      'in fondo', (tester) async {
    // Quindici marcatori: il primo ne ha fatti 15, l'ultimo 1. Io sono il tredicesimo.
    final roster = [
      for (var i = 1; i <= 15; i++)
        _player(i == 13 ? 'io' : 'g$i', 'Giocatore $i'),
    ];
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => _now),
          rosaProvider.overrideWith((ref) => Stream.value(roster)),
          specialCardsProvider.overrideWith((ref) => Stream.value(const [])),
          profileProvider.overrideWith(
            (ref) => Stream.value(
              const Profile(
                id: 'io',
                displayName: 'Giocatore 13',
                role: ClubRole.giocatore,
                active: true,
              ),
            ),
          ),
          matchesProvider.overrideWith(
            (ref) => Stream.value([
              _match(
                DateTime.utc(2026, 11, 3, 21, 30),
                scorers: [
                  for (var i = 1; i <= 15; i++) 'Giocatore $i (${16 - i})',
                ].join(', '),
              ),
            ]),
          ),
        ],
        child: MaterialApp(theme: buildTheme(), home: const SeasonPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MiniCard), findsNWidgets(3));
    for (var i = 4; i <= 15; i++) {
      expect(
        find.text('Giocatore $i'),
        i <= 10 || i == 13 ? findsOneWidget : findsNothing,
        reason: 'Giocatore $i',
      );
    }
    expect(
      find.bySemanticsLabel('13º posto, tu, Giocatore 13, 3 gol, in 1 partita'),
      findsOneWidget,
    );
  });
}
