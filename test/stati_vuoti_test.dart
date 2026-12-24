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
}
