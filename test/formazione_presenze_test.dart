import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/formazione/formation_repository.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/presenze/attendance_repository.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

/// Lunedì 21 dicembre 2026, serata di allenamento, dopo le 18:30.
final monday = italyAt(2026, 12, 21, 19);

/// Le presenze di stasera: Rossi in ritardo, Bianchi assente, Neri segnato assente dal
/// server perché non ha risposto, il Direttivo della demo presente.
class _Answers implements AttendanceRepository {
  _Answers([this.everyone = false]);

  /// Tutti presenti.
  final bool everyone;

  @override
  Stream<List<AttendanceEntry>> watchSince(DateTime from) => Stream.value([
    for (final (id, status, note, auto) in const [
      ('demo', AttendanceStatus.presente, null, false),
      ('p2', AttendanceStatus.ritardo, 'Esco tardi da lavoro', false),
      ('p3', AttendanceStatus.assente, 'Lavoro fuori', false),
      ('p4', AttendanceStatus.assente, null, true),
    ])
      AttendanceEntry(
        playerId: id,
        date: DateTime(2026, 12, 21),
        status: everyone ? AttendanceStatus.presente : status,
        arrivalTime: '21:50',
        note: everyone ? null : note,
        auto: !everyone && auto,
      ),
  ]);

  @override
  Future<void> save(AttendanceEntry entry) async {}
}

/// L'editor del Direttivo, con Neri, Bianchi, il Direttivo e Rossi in campo.
Future<void> openEditor(
  WidgetTester tester, {
  DateTime? now,
  bool everyone = false,
}) async {
  await startAppAt(
    tester,
    now ?? monday,
    overrides: [
      attendanceRepositoryProvider.overrideWithValue(_Answers(everyone)),
    ],
  );
  await goToSection(tester, 'Formazione');
  await tester.tap(find.text('Prepara la formazione'));
  await tester.pumpAndSettle();
}

Future<void> askToPublish(WidgetTester tester) async {
  final publish = find.text('Pubblica la formazione di stasera');
  await tester.scrollUntilVisible(
    publish,
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.ensureVisible(publish);
  await tester.pumpAndSettle();
  await tester.tap(publish);
  await tester.pumpAndSettle();
  expect(find.text('Pubblicare la formazione?'), findsOneWidget);
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets('Chi gioca: prima chi c\'è, poi chi non ha risposto e gli '
      'assenti', (tester) async {
    // Il foglio tirato su, per vederlo tutto.
    Future<void> openSheet(Finder place) async {
      await tester.tap(place);
      await tester.pumpAndSettle();
      await tester.drag(find.text('CHI GIOCA DC?'), const Offset(0, -300));
      await tester.pumpAndSettle();
    }

    await openEditor(tester);
    await openSheet(find.text('4 Bianchi'));
    final rows = [
      'CI SONO · 2',
      'Marco Rossi',
      'ATT · Arrivo alle 21:50 · Esco tardi da lavoro · già in campo: verrà '
          'spostato',
      'NON HANNO RISPOSTO · 1',
      'Andrea Neri',
      'ASSENTI · 1',
      'Luca Bianchi',
      'DC · Lavoro fuori',
    ];
    var previous = 0.0;
    for (final row in rows) {
      final y = tester.getTopLeft(find.text(row)).dy;
      expect(y, greaterThan(previous), reason: row);
      previous = y;
    }
    // Un assente si può scegliere lo stesso: magari ha avvisato a voce.
    await tester.tap(find.text('Libera la posizione'));
    await tester.pumpAndSettle();
    expect(find.text('4 Bianchi'), findsNothing);
    await openSheet(find.bySemanticsLabel("DC: ruolo all'IA").first);
    await tester.tap(find.text('Luca Bianchi'));
    await tester.pumpAndSettle();
    expect(find.text('4 Bianchi'), findsOneWidget);
  });

  testWidgets('Chi gioca: il ruolo, poi chi è ancora libero, poi i più forti', (
    tester,
  ) async {
    await openEditor(tester, everyone: true);
    await tester.tap(find.text('4 Bianchi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Libera la posizione'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 Neri'));
    await tester.pumpAndSettle();
    double y(String name) => tester.getTopLeft(find.text(name)).dy;
    // Il portiere; Bianchi (78), libero; Rossi (86) e il Direttivo (82), già in campo.
    expect(y('Luca Bianchi'), greaterThan(y('Andrea Neri')));
    expect(y('Marco Rossi'), greaterThan(y('Luca Bianchi')));
    expect(y('Demo Direttivo'), greaterThan(y('Marco Rossi')));
  });

  testWidgets('In campo e sotto: chi c\'è, chi manca e quanti sono', (
    tester,
  ) async {
    await openEditor(tester);
    for (final label in [
      'CDC: Demo Direttivo, presente',
      'ATT: Marco Rossi, in ritardo, arrivo alle 21:50',
      'DC: Luca Bianchi, assente',
      'POR: Andrea Neri, non ha risposto',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    expect(find.text('ASSENTE'), findsOneWidget);
    expect(find.text('21:50'), findsOneWidget);
    expect(find.text('?'), findsOneWidget);
    await scrollAndTap(
      tester,
      find.text(
        'Stasera: 1 presente · 1 in ritardo · 1 assente · 1 senza risposta',
      ),
    );
    expect(find.text('PRESENZE DI STASERA'), findsOneWidget);
  });

  testWidgets('Prima di pubblicare dice i nomi dei titolari che mancano', (
    tester,
  ) async {
    await openEditor(tester);
    await askToPublish(tester);
    Finder inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );
    expect(inDialog('Titolare assente'), findsOneWidget);
    expect(inDialog('Luca Bianchi'), findsOneWidget);
    expect(inDialog('Titolare senza risposta'), findsOneWidget);
    expect(inDialog('Andrea Neri'), findsOneWidget);
    expect(inDialog('Marco Rossi'), findsNothing);
    await tester.tap(find.text('Pubblica lo stesso'));
    await tester.pumpAndSettle();
    expect(find.text('Ripubblica e avvisa i giocatori'), findsOneWidget);
  });

  testWidgets('Con tutti presenti la domanda è quella di sempre', (
    tester,
  ) async {
    await openEditor(tester, everyone: true);
    expect(find.text('?'), findsNothing);
    await askToPublish(tester);
    expect(find.textContaining('Titolar'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Pubblica'), findsOneWidget);
  });

  testWidgets('Panchina: gli assenti a parte; chi non ha risposto lo vede solo '
      'il Direttivo', (tester) async {
    final server = DemoFormationRepository(clock: () => monday);
    final f = await server.loadCurrent(Team.milanac);
    await server.publish(
      f.copyWith(
        players: {
          for (final e in f.players.entries)
            if (e.value == 'p2' || e.value == 'demo') e.key: e.value,
        },
      ),
    );
    await startAppAt(
      tester,
      monday,
      overrides: [
        formationRepositoryProvider.overrideWithValue(server),
        attendanceRepositoryProvider.overrideWithValue(_Answers()),
      ],
    );
    double y(String text) => tester.getTopLeft(find.textContaining(text)).dy;

    await goToSection(tester, 'Formazione');
    await tester.scrollUntilVisible(find.textContaining('Luca Bianchi'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Nessun altro, per ora.'), findsOneWidget);
    expect(find.text('NON HANNO RISPOSTO'), findsNothing);
    expect(y('Andrea Neri'), greaterThan(y('ASSENTI STASERA')));
    expect(y('Luca Bianchi'), greaterThan(y('ASSENTI STASERA')));

    await tester.scrollUntilVisible(find.text('Modifica'), -200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modifica'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('Luca Bianchi'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(y('Andrea Neri'), greaterThan(y('NON HANNO RISPOSTO')));
    expect(y('ASSENTI STASERA'), greaterThan(y('Andrea Neri')));
    expect(y('Luca Bianchi'), greaterThan(y('ASSENTI STASERA')));
  });

  testWidgets(
    'Un giorno senza serata: niente presenze, e pubblicando lo dice',
    (tester) async {
      await openEditor(tester, now: italyAt(2026, 12, 26, 19));
      expect(find.textContaining('Stasera:'), findsNothing);
      expect(find.bySemanticsLabel('DC: Luca Bianchi'), findsOneWidget);
      await tester.tap(find.text('4 Bianchi'));
      await tester.pumpAndSettle();
      expect(find.text('Marco Rossi'), findsOneWidget);
      expect(find.textContaining('CI SONO'), findsNothing);
      Navigator.of(tester.element(find.text('CHI GIOCA DC?'))).pop();
      await tester.pumpAndSettle();
      await askToPublish(tester);
      expect(find.textContaining('Stasera MILANAC non gioca'), findsOneWidget);
    },
  );

  testWidgets('Telefono piccolo e scritte grandi: niente sborda', (
    tester,
  ) async {
    await openEditor(tester);
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('4 Bianchi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4 Bianchi'));
    await tester.pumpAndSettle();
    expect(find.text('CHI GIOCA DC?'), findsOneWidget);
    Navigator.of(tester.element(find.text('CHI GIOCA DC?'))).pop();
    await tester.pumpAndSettle();
    await askToPublish(tester);
    expect(find.text('Pubblica lo stesso'), findsOneWidget);
  });
}
