import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/shared/ui.dart';

void main() {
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
}
