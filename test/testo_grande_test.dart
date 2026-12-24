import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/shared/ui.dart';

import 'helpers.dart';
import 'layout_pc_test.dart' show startApp;

/// L'app demo su un telefono largo [width] punti, con il testo ingrandito [text] volte.
Future<void> startPhone(
  WidgetTester tester, {
  required double text,
  double width = 360,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await startApp(tester, size: Size(width, width == 320 ? 640 : 780));
}

/// Il testo si vede tutto: non è tagliato né in larghezza né in altezza.
void expectWhole(WidgetTester tester, Finder text) {
  final p = tester.renderObject<RenderParagraph>(text);
  final what = p.text.toPlainText();
  expect(p.didExceedMaxLines, isFalse, reason: what);
  expect(
    p.size.height,
    greaterThanOrEqualTo(p.getMaxIntrinsicHeight(p.size.width) - .5),
    reason: what,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('it');
    // I caratteri veri: i testi si misurano come sul telefono.
    for (final (family, weights) in [
      (bodyFont, ['400', '500', '600', '700']),
      (sportFont, ['500', '600', '700']),
    ]) {
      final font = FontLoader(family);
      for (final w in weights) {
        font.addFont(rootBundle.load('assets/fonts/$family-$w.ttf'));
      }
      await font.load();
    }
  });

  testWidgets('Testo doppio: schede, filtri e numeri si leggono interi', (
    tester,
  ) async {
    await startPhone(tester, text: 2);
    Finder inside(Type box) =>
        find.descendant(of: find.byType(box), matching: find.byType(Text));

    await goToPath(tester, '/partite?scheda=risultati');
    for (final box in [SegmentedTabs, FilterPill]) {
      final texts = inside(box).evaluate().length;
      expect(texts, greaterThan(2));
      for (var i = 0; i < texts; i++) {
        expectWhole(tester, inside(box).at(i));
      }
    }
    // Le schede si dividono lo spazio senza uscire dalla loro riga.
    expect(
      tester.getRect(find.text('Calendario')).right,
      lessThan(tester.getRect(find.text('Risultati')).left),
    );

    await goToPath(tester, '/chat');
    expectWhole(tester, inside(CountBadge).first);
    await goToPath(tester, '/tattiche');
    expectWhole(tester, inside(FilterPill).first);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Presenze" nella barra resta su una riga, anche a 320 punti', (
    tester,
  ) async {
    await startPhone(tester, text: 1.3, width: 320);
    double height(String tab) => tester
        .getSize(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(tab),
          ),
        )
        .height;
    expect(height('Presenze'), height('Chat'));
  });

  testWidgets('Lavagna: con il testo doppio il campo resta grande e il titolo '
      'intero', (tester) async {
    final heights = <double>[];
    for (final text in [1.3, 2.0]) {
      await startPhone(tester, text: text, width: 320);
      await goToPath(tester, '/lavagna');
      heights.add(tester.getSize(find.byKey(const ValueKey('lavagna'))).height);
      expectWhole(tester, find.text('LAVAGNA'));
      expectWhole(tester, find.text('Registra'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
    expect(heights.last, heights.first);
  });

  testWidgets('Colonna sonora: il titolo che va a capo resta al centro', (
    tester,
  ) async {
    await startPhone(tester, text: 2, width: 320);
    await goToPath(tester, '/musica');
    final title = tester.renderObject<RenderParagraph>(
      find.text('Nessuna musica'),
    );
    Rect word(int from, int to) => title
        .getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to))
        .single
        .toRect();
    final first = word(0, 7), second = word(8, 14);
    expect(second.top, greaterThan(first.top));
    for (final line in [first, second]) {
      expect(line.center.dx, closeTo(title.size.width / 2, 1));
    }
  });

  testWidgets('Classifica con il testo doppio: i numeri della squadra uno '
      'sotto l\'altro, con il loro nome intero', (tester) async {
    await startPhone(tester, text: 2, width: 320);
    await goToPath(tester, '/partite?scheda=tornei');
    await tester.tap(find.text('FVPA SERIE B'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Aggiorna'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Aggiorna'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MILANAC').last);
    await tester.pumpAndSettle();
    expect(find.text('MODIFICA SQUADRA'), findsOneWidget);
    for (final field in ['Vinte', 'Perse', 'Gol subiti']) {
      expectWhole(tester, find.text(field));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Regolamento da scrivere: con il testo doppio il benvenuto scorre '
    'insieme agli articoli',
    (tester) async {
      await startPhone(tester, text: 2, width: 320);
      await goToPath(tester, '/regolamento/scrivi');
      expect(find.textContaining('Benvenuto nel Direttivo!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
