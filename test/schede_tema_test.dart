import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/shared/ui.dart';

void main() {
  testWidgets('Titolo di una sezione: quello che sta a destra va sotto quando '
      'non ci sta, e il titolo non si schiaccia', (tester) async {
    Future<(Rect, Rect)> at(double width) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: const SectionLabel(
                'Stasera',
                trailing: SizedBox(width: 150, height: 24, child: Text('Ore')),
              ),
            ),
          ),
        ),
      );
      return (
        tester.getRect(find.text('STASERA')),
        tester.getRect(find.text('Ore')),
      );
    }

    var (title, side) = await at(400);
    expect(side.left, 250);
    expect(title.center.dy, closeTo(side.center.dy, 1));
    (title, side) = await at(200);
    expect(side.top, greaterThanOrEqualTo(title.bottom));
    expect(side.left, title.left);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pulsante con la scritta su due righe: al centro e staccata dai '
      'bordi; su una riga resta alto 48', (tester) async {
    Future<(Rect, Rect)> at(double width) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Center(
            child: SizedBox(
              width: width,
              child: FilledButton(
                onPressed: () {},
                child: const Text('Completa la carta'),
              ),
            ),
          ),
        ),
      );
      return (
        tester.getRect(find.byType(FilledButton)),
        tester.getRect(find.text('Completa la carta')),
      );
    }

    var (button, text) = await at(600);
    expect(button.height, 48);
    (button, text) = await at(220);
    expect(text.height, greaterThan(30));
    expect(text.top - button.top, greaterThanOrEqualTo(6));
    expect(button.bottom - text.bottom, greaterThanOrEqualTo(6));
    final label = tester.widget<RichText>(
      find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(RichText),
      ),
    );
    expect(label.textAlign, TextAlign.center);
  });

  testWidgets('Medaglie: tre per riga sui telefoni, due con il testo grande su '
      'un telefono stretto, di più dove c\'è posto', (tester) async {
    Future<int> perRow(double width, [double scale = 1]) async {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: MedalGrid(
                  children: [
                    for (var i = 0; i < 12; i++) const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final boxes = find.descendant(
        of: find.byType(Wrap),
        matching: find.byWidgetPredicate(
          (w) => w is SizedBox && w.height == 20,
        ),
      );
      final tops = [
        for (var i = 0; i < 12; i++) tester.getTopLeft(boxes.at(i)).dy,
      ];
      return tops.where((y) => y == tops.first).length;
    }

    expect(await perRow(272), 3); // 320 px
    expect(await perRow(364), 3); // 412 px
    expect(await perRow(272, 1.3), 2);
    expect(await perRow(312, 1.3), 3);
    expect(await perRow(272, 2), 2);
    expect(await perRow(600), 5);
  });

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
