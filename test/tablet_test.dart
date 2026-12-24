import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/shared/app_shell.dart';

import 'helpers.dart';
import 'layout_pc_test.dart' show startApp;

/// Lo schermo di un iPad (Air 11") in verticale: sotto la soglia del layout da PC.
const tablet = Size(820, 1180);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets(
    'Tablet: il campo della lavagna e gli strumenti stanno al centro',
    (tester) async {
      await startApp(tester, size: tablet);
      await goToPath(tester, '/lavagna');

      final board = find.byKey(const ValueKey('lavagna'));
      expect(tester.getCenter(board).dx, closeTo(tablet.width / 2, 1));
      final margin = (tablet.width - ContentWidth.maxWidth) / 2;
      for (final label in ['Gettoni', 'Pulisci']) {
        final x = tester.getCenter(find.text(label)).dx;
        expect(x, greaterThan(margin));
        expect(x, lessThan(tablet.width - margin));
      }
      expect(tester.takeException(), isNull);
    },
  );
}
