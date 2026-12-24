import 'dart:io';

import 'package:flutter/material.dart' show AppLifecycleState, NavigationBar;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/app_version.dart';
import 'package:milanac/features/risultati/opponent_crest.dart';

import 'helpers.dart';
import 'home_test.dart' show startAppAt, weekdayInItalyAt;

const _title = 'C\'è una versione nuova';

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  /// Home di un APK di prova con la build 263581412, quando nella release c'è [latest].
  Future<void> start(
    WidgetTester tester, {
    int? mine = 263581412,
    required Future<String> Function() latest,
    DateTime Function()? clock,
  }) => startAppAt(
    tester,
    weekdayInItalyAt(17),
    clock: clock,
    overrides: [
      appVersionProvider.overrideWithValue('1.1.0 (263581412)'),
      testApkBuildProvider.overrideWithValue(mine),
      latestTestApkProvider.overrideWithValue(latest),
    ],
  );

  testWidgets('APK di prova: la versione nuova si vede in Home e nelle '
      'Impostazioni, con il numero di quella installata', (tester) async {
    await start(
      tester,
      latest: () async => '{"versione": "1.1.0", "build": 263581447}',
    );
    expect(find.text(_title), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text(_title)).dy,
      lessThan(tester.getTopLeft(find.byType(NavigationBar)).dy),
      reason: 'si vede senza scorrere',
    );
    await goToSection(tester, 'Impostazioni');
    await tester.scrollUntilVisible(
      find.text('Versione 1.1.0 (263581412)'),
      300,
    );
    expect(find.text(_title), findsOneWidget);
    // Gli store chiedono che si capisca: non è l'app di una squadra o di un gioco.
    expect(find.textContaining('Non siamo affiliati'), findsOneWidget);
  });

  testWidgets('Nessun avviso con l\'ultima versione', (tester) async {
    await start(
      tester,
      latest: () async => '{"versione": "1.1.0", "build": 263581412}',
    );
    expect(find.text(_title), findsNothing);
  });

  // Un avvio per prova: due nella stessa lascerebbero in sospeso i provider del primo.
  for (final (caso, latest) in <(String, Future<String> Function())>[
    ('senza rete', () => throw const SocketException('niente')),
    ('con una risposta strana', () async => '<html>404</html>'),
  ]) {
    testWidgets('Nessun avviso $caso', (tester) async {
      await start(tester, latest: latest);
      expect(find.text(_title), findsNothing);
    });
  }

  testWidgets('Al ritorno sull\'app si ricontrolla, ma non prima di sei ore', (
    tester,
  ) async {
    var now = weekdayInItalyAt(9);
    var build = 263581412;
    await start(
      tester,
      clock: () => now,
      latest: () async => '{"versione": "1.1.0", "build": $build}',
    );
    build++;
    Future<void> backAfter(Duration away) async {
      now = now.add(away);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    await backAfter(const Duration(hours: 5));
    expect(find.text(_title), findsNothing);
    await backAfter(const Duration(hours: 1));
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('L\'app dei negozi non controlla: si aggiorna da sola', (
    tester,
  ) async {
    await start(
      tester,
      mine: null,
      latest: () => fail('non deve chiedere niente'),
    );
    expect(find.text(_title), findsNothing);
  });

  // Gli stessi numeri calcolati da JavaScript (nella web app): se cambiano, gli scudetti
  // di chi usa il browser non sono più quelli del telefono.
  test('scudetti degli avversari uguali sul telefono e nel browser', () {
    expect(
      [
        for (final name in const [
          'Atletico Virtuale',
          'Dinamo Pixel',
          'Real Controller',
          'Sporting Pad',
          'Lupi FC',
          'F.C. Joystick',
          'Lince',
          ' milano EST ',
        ])
          (OpponentColors.indexOf(name), OpponentColors.patternOf(name).index),
      ],
      const [(6, 1), (3, 2), (11, 1), (4, 3), (0, 2), (2, 2), (8, 3), (11, 1)],
    );
  });
}
