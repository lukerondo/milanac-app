import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/tornei/standings_table.dart';
import 'package:milanac/features/tornei/tournaments_repository.dart';

const _rows = [
  StandingRow(
    teamName: 'MILANAC FUTURO',
    won: 2,
    drawn: 1,
    goalsFor: 7,
    goalsAgainst: 3,
    isUs: true,
  ),
  StandingRow(
    teamName: 'Sporting Joystick',
    won: 1,
    drawn: 1,
    lost: 1,
    goalsFor: 12,
    goalsAgainst: 10,
  ),
];

/// La classifica dentro una pagina larga [width], con i margini di sempre.
Future<void> pumpTable(
  WidgetTester tester,
  double width, {
  double text = 1,
  ValueChanged<StandingRow>? onTap,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ListView(
            children: [StandingsTable(rows: _rows, onTap: onTap)],
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // I caratteri veri: i nomi si misurano come sul telefono.
    for (final (family, file) in [
      (bodyFont, 'Barlow-500'),
      (bodyFont, 'Barlow-700'),
      (sportFont, 'Oswald-600'),
    ]) {
      final font = FontLoader(family)
        ..addFont(rootBundle.load('assets/fonts/$file.ttf'));
      await font.load();
    }
  });

  for (final width in [320.0, 360.0, 390.0]) {
    testWidgets('Telefono da ${width.toInt()} punti: nomi interi su una riga, '
        'vittorie e gol sotto, punti a destra', (tester) async {
      await pumpTable(tester, width);
      for (final r in _rows) {
        final name = tester.getSize(find.text(r.teamName));
        expect(name.height, lessThan(24), reason: '${r.teamName} su una riga');
      }
      expect(find.text('2V 1N 0P · gol 7:3'), findsOneWidget);
      expect(find.text('1V 1N 1P · gol 12:10'), findsOneWidget);
      expect(find.text('V'), findsNothing);
      final points = tester.getRect(find.text('7'));
      expect(points.left, greaterThan(width - 70));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Testo del telefono al doppio: va a capo, niente trabocca', (
    tester,
  ) async {
    await pumpTable(tester, 320, text: 2);
    expect(find.text('MILANAC FUTURO'), findsOneWidget);
    expect(find.text('2V 1N 0P · gol 7:3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tablet: tutte le colonne', (tester) async {
    await pumpTable(tester, 752);
    for (final title in ['G', 'V', 'N', 'P', 'Gol', 'Pt']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('12:10'), findsOneWidget);
    expect(find.text('2V 1N 0P · gol 7:3'), findsNothing);
  });

  testWidgets(
    'Lettore dello schermo: ogni squadra è una frase, che il Direttivo '
    'può toccare',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final tapped = <String>[];
      await pumpTable(tester, 360, onTap: (r) => tapped.add(r.teamName));
      final row = find.semantics.byLabel(
        '1ª MILANAC FUTURO, 7 punti: 2 vinte, 1 pari, 0 perse, gol 7 a 3',
      );
      expect(row, findsOne);
      tester.semantics.tap(row);
      await tester.tap(find.text('Sporting Joystick'));
      expect(tapped, ['MILANAC FUTURO', 'Sporting Joystick']);
      semantics.dispose();
    },
  );
}
