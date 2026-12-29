import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/theme.dart';

import 'helpers.dart';
import 'home_test.dart';

/// I testi in vista tagliati o con una parola spezzata a metà. Le icone non contano, e la
/// barra in basso ha i suoi test.
List<String> _broken() => [
  for (final e in find.byType(RichText).evaluate())
    if (e.findAncestorWidgetOfExactType<NavigationBar>() == null)
      if (e.renderObject case final RenderParagraph r
          when r.didExceedMaxLines ||
              r.softWrap &&
                  r.getMinIntrinsicWidth(double.infinity) > r.size.width + .5)
        if (r.text.toPlainText() case final text
            when text.contains(RegExp(r'\w')))
          text,
];

/// Le pagine della vetrina con i caratteri veri, sul telefono più stretto e con il testo
/// ingrandito: di "79" non si deve leggere "7".
void main() {
  setUpAll(() async {
    await initializeDateFormatting('it');
    for (final family in [bodyFont, sportFont]) {
      final loader = FontLoader(family);
      for (final w in ['400', '500', '600', '700']) {
        loader.addFont(rootBundle.load('assets/fonts/$family-$w.ttf'));
      }
      await loader.load();
    }
  });

  // Un giorno qualunque e uno vicino a Capodanno: la riga della Sala Direttivo dice la festa
  // su cui decidere, e i nomi delle feste sono parole lunghe.
  for (final (scale, day) in [
    (1.3, italyAt(2026, 10, 14, 17)),
    (2.0, italyAt(2026, 10, 14, 17)),
    (2.0, italyAt(2026, 12, 29, 17)),
  ]) {
    testWidgets('Testo a $scale su 320 px, ${day.month}/${day.day}: niente '
        'numeri tagliati né parole spezzate', (tester) async {
      await startAppAt(tester, day);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      // Lunga quanto basta per avere in vista tutta la pagina.
      tester.view.physicalSize = const Size(320 * 3, 4000 * 3);
      for (final path in ['/club', '/rosa', '/carte-speciali', '/albo-doro']) {
        await goToPath(tester, path);
        expect(_broken(), isEmpty, reason: path);
      }
      await tester.tap(find.text('2025/26'));
      await tester.pumpAndSettle();
      expect(find.text('TROFEI'), findsOneWidget);
      expect(_broken(), isEmpty, reason: 'Albo d\'oro con i trofei');
      await goToPath(tester, '/profilo');
      expect(find.text('Carta della settimana'), findsWidgets);
      expect(_broken(), isEmpty, reason: 'profilo');
      expect(tester.takeException(), isNull);
    });
  }
}
