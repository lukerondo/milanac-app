import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/appearance.dart';
import 'package:milanac/core/clock.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/auth/login_page.dart';
import 'package:milanac/features/calendario/calendario_page.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/impostazioni/impostazioni_page.dart';
import 'package:milanac/features/risultati/match.dart';
import 'package:milanac/features/risultati/matches_repository.dart';
import 'package:milanac/features/risultati/risultati_page.dart';
import 'package:milanac/shared/sections.dart';
import 'package:milanac/shared/ui.dart';

import 'chat_test.dart' show openChannel, startChat;
import 'home_test.dart' show italyAt, startAppAt;

/// Testi misurati con i caratteri veri, su un telefono stretto (360 dp).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('it');
    // Nei test il carattere predefinito è un segnaposto: si carica Barlow per davvero,
    // così le misure dei testi sono quelle del telefono.
    final barlow = FontLoader(bodyFont);
    for (final w in ['400', '500', '600', '700']) {
      barlow.addFont(rootBundle.load('assets/fonts/Barlow-$w.ttf'));
    }
    await barlow.load();
    final oswald = FontLoader(sportFont);
    for (final w in ['500', '600', '700']) {
      oswald.addFont(rootBundle.load('assets/fonts/Oswald-$w.ttf'));
    }
    await oswald.load();
  });

  void phone360(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('Aspetto a 360 dp: le tre scelte si leggono intere', (
    tester,
  ) async {
    phone360(tester);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: buildTheme(), home: const ImpostazioniPage()),
      ),
    );
    await tester.pumpAndSettle();
    Finder label(String text) => find.descendant(
      of: find.byType(SegmentedTabs),
      matching: find.text(text),
    );
    await tester.ensureVisible(find.byType(SegmentedTabs));
    await tester.pumpAndSettle();
    // Dove una scelta non ci sta si stringe (serve con il testo grande): qui non succede.
    double room(String text) => tester
        .renderObject<RenderBox>(
          find.ancestor(of: label(text), matching: find.byType(FittedBox)),
        )
        .constraints
        .maxWidth;
    for (final a in Appearance.values) {
      final text = tester.renderObject<RenderParagraph>(label(a.label));
      expect(
        text.size.width,
        lessThanOrEqualTo(room(a.label)),
        reason: a.label,
      );
    }

    // L'etichetta di prima era troppo lunga ("Come il telef…").
    final auto = tester.renderObject<RenderParagraph>(label('Automatico'));
    final before = TextPainter(
      text: TextSpan(text: 'Come il telefono', style: auto.text.style),
      textDirection: TextDirection.ltr,
      textScaler: auto.textScaler,
    )..layout();
    expect(before.width, greaterThan(room('Automatico')));
    before.dispose();
  });

  testWidgets(
    'A 320 dp con il testo grande le etichette in basso stanno su una '
    'riga',
    (tester) async {
      await startAppAt(tester, italyAt(2026, 12, 21, 17));
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      Future<void> check(double scale) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        for (final t in MainTab.values) {
          final text = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text(t.label),
            ),
          );
          expect(
            text.size.height,
            lessThan(24),
            reason: '${t.label}, testo $scale',
          );
        }
      }

      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final scale in [1.0, 1.3, 2.0]) {
        await check(scale);
      }
    },
  );

  testWidgets(
    'Chat: la riga di scrittura resta bassa anche a 320 dp, con i tasti '
    'da 48, e mentre si scrive il testo ha più posto',
    (tester) async {
      final handle = tester.ensureSemantics();
      await startChat(tester);
      await openChannel(tester, 'Generale');
      final field = find.byType(TextField);
      Finder button(String tooltip) => find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      );
      final photo = button('Aggiungi una foto');
      final poll = button('Crea un sondaggio');
      for (final (width, text) in [
        (390, 1.0),
        (360, 1.0),
        (320, 1.0),
        (320, 1.3),
      ]) {
        tester.view.physicalSize = Size(width * 3, 2340);
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        // Una riga sola: con l'invito che andava a capo era alta 70.
        expect(
          tester.getSize(field).height,
          lessThan(55),
          reason: '$width, $text',
        );
        for (final b in [photo, poll, button('Emoji')]) {
          expect(tester.getSize(b), const Size(48, 48));
        }
      }
      // Il lettore di schermo dice il nome del campo una volta sola.
      expect(find.bySemanticsLabel('Messaggio'), findsOneWidget);

      tester.view.physicalSize = const Size(1080, 2340);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.enterText(field, 'Ci sono');
      await tester.pumpAndSettle();
      expect(poll, findsNothing);
      expect(photo, findsOneWidget);
      // Prima erano 142.
      expect(
        tester.getSize(find.byType(EditableText)).width,
        greaterThanOrEqualTo(170),
      );
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
      expect(poll, findsOneWidget);
      handle.dispose();
    },
  );

  testWidgets('Partite a 360 dp, con il testo grande: la locandina e le ultime '
      'cinque ci stanno e i nomi non si spezzano', (tester) async {
    phone360(tester);
    final now = italyAt(2026, 12, 21, 17);
    final matches = DemoMatchesRepository(clock: () => now);
    for (var day = 1; day <= 3; day++) {
      await matches.save(
        ClubMatch(
          id: '',
          kind: MatchKind.torneo,
          opponent: 'Dopolavoro Ferroviario Novara $day',
          playedAt: DateTime.utc(2026, 12, 20 - day, 21, 30),
          goalsFor: 12,
          goalsAgainst: 10,
        ),
      );
    }
    Future<void> show(Widget page) => tester.pumpWidget(
      ProviderScope(
        key: ValueKey(page.runtimeType),
        overrides: [
          clockProvider.overrideWithValue(() => now),
          eventsRepositoryProvider.overrideWithValue(
            DemoEventsRepository(now: now),
          ),
          matchesRepositoryProvider.overrideWithValue(matches),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.3,
            child: child!,
          ),
          home: Scaffold(body: page),
        ),
      ),
    );

    await show(const CalendarioPage());
    await tester.pumpAndSettle();
    final name = tester.renderObject<RenderParagraph>(
      find.text('ATLETICO VIRTUALE'),
    );
    expect(name.didExceedMaxLines, isFalse);
    // Ogni parola sta sulla sua riga: due riquadri di testo, uno per parola.
    expect(
      name.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 8),
      ),
      hasLength(1),
    );
    expect(tester.takeException(), isNull);

    await show(const RisultatiPage());
    await tester.pumpAndSettle();
    final cells = find.bySemanticsLabel(RegExp(r' \d+ a \d+ contro '));
    expect(cells, findsNWidgets(5));
    for (var i = 0; i < 5; i++) {
      final cell = tester.getRect(cells.at(i));
      expect(cell.left, greaterThanOrEqualTo(16));
      expect(cell.right, lessThanOrEqualTo(344));
      // Si toccano con un dito.
      expect(cell.width, greaterThanOrEqualTo(48));
      expect(cell.height, greaterThanOrEqualTo(48));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Password dimenticata?", "Mostra" e i suggerimenti in Barlow', (
    tester,
  ) async {
    phone360(tester);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: buildTheme(), home: const LoginPage()),
      ),
    );
    await tester.pumpAndSettle();
    String? family(String text) => tester
        .renderObject<RenderParagraph>(find.text(text))
        .text
        .style
        ?.fontFamily;
    expect(family('Password dimenticata?'), bodyFont);
    expect(family('Mostra'), bodyFont);
    for (final b in Brightness.values) {
      expect(buildTheme(b).tooltipTheme.textStyle?.fontFamily, bodyFont);
    }
  });
}
