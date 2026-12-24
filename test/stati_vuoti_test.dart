import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/features/formazione/empty_pitch.dart';

import 'helpers.dart';
import 'home_test.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets('Formazione non pubblicata: il campo con le carte coperte, il '
      'testo sotto e non sopra i giocatori', (tester) async {
    await startAppAt(tester, todayAt(17));
    await goToPath(tester, '/formazione');
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    await tester.pumpAndSettle();
    final pitch = find.descendant(
      of: find.byType(EmptyPitch),
      matching: find.byType(AspectRatio),
    );
    final title = find.text('FORMAZIONE IN ARRIVO');
    final text = find.textContaining('non è ancora stata pubblicata');
    expect(
      tester.getTopLeft(title).dy,
      greaterThan(tester.getBottomLeft(pitch).dy),
    );
    expect(
      tester.getTopLeft(text).dy,
      greaterThan(tester.getBottomLeft(title).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Riposo in Home: si risponde già per la prossima serata, e dopo '
      'la risposta il pulsante non c\'è più', (tester) async {
    await startAppAt(tester, italyAt(2026, 11, 8, 17));
    final button = find.text('Rispondi per lunedì');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('LUNEDÌ 9 NOVEMBRE · MILANAC'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Presente').first);
    await tester.pumpAndSettle();
    await goToSection(tester, 'Home');
    // La Home è rimasta dove era: si torna su, alla scheda di stasera.
    await tester.scrollUntilVisible(
      find.text('RIPOSO'),
      -150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Prossima serata: Lunedì'), findsOneWidget);
    expect(button, findsNothing);
  });

  testWidgets('Riposo in Home con la partita lunedì: si risponde dalla '
      'locandina, non due volte', (tester) async {
    await startAppAt(tester, italyAt(2026, 11, 7, 17));
    expect(find.textContaining('Prossima serata: Lunedì'), findsOneWidget);
    expect(find.text('PROSSIMA PARTITA · FVPA'), findsOneWidget);
    expect(find.text('Rispondi per lunedì'), findsNothing);
  });
}
