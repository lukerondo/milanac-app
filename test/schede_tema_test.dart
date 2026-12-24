import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/shared/ui.dart';

import 'helpers.dart';
import 'home_test.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  for (final brightness in Brightness.values) {
    final p = brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;

    testWidgets('Righe con interruttore (${brightness.name}): titolo pieno, '
        'spiegazione grigia', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Scaffold(
            body: SwitchListTile(
              title: const Text('Vibrazioni'),
              subtitle: const Text('Ai tocchi e ai gol.'),
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      Color? colorOf(String text) =>
          DefaultTextStyle.of(tester.element(find.text(text))).style.color;
      expect(colorOf('Vibrazioni'), p.text);
      expect(colorOf('Ai tocchi e ai gol.'), p.textMuted);
    });

    testWidgets('Scheda (${brightness.name}): si stacca dal fondo con la luce '
        'nello scuro, con un\'ombra nel chiaro', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: const Scaffold(body: AppCard(child: Text('Scheda'))),
        ),
      );
      final shadows = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(AppCard),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((b) => b.decoration)
          .whereType<ShapeDecoration>()
          .expand((d) => d.shadows ?? const <BoxShadow>[]);
      final light = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byType(AppCard),
              matching: find.byType(CustomPaint),
            ),
          )
          .where((c) => c.painter != null && '${c.painter}'.contains('Light'));
      expect(shadows, p.isDark ? isEmpty : isNotEmpty);
      expect(light, p.isDark ? isNotEmpty : isEmpty);
    });
  }

  testWidgets('Impostazioni: le frecce delle righe stanno in colonna, anche '
      'dove c\'è un dettaglio', (tester) async {
    await startAppAt(tester, todayAt(17));
    await goToPath(tester, '/impostazioni');
    final arrows = find.byIcon(Icons.chevron_right_rounded);
    expect(arrows, findsAtLeastNWidgets(3));
    expect({
      for (final e in arrows.evaluate())
        tester.getRect(find.byWidget(e.widget)).right,
    }, hasLength(1));
  });
}
