import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/features/club/club_tiles.dart';
import 'package:milanac/features/home/home_page.dart';
import 'package:milanac/shared/app_shell.dart';
import 'package:milanac/shared/column_sides.dart';
import 'package:milanac/shared/scene.dart';

import 'helpers.dart';
import 'layout_pc_test.dart' show laptop, resize, startApp;

/// Lo schermo di un iPad (Air 11") in verticale: sotto la soglia del layout da PC.
const tablet = Size(820, 1180);

/// L'elenco (il primo) dentro [of].
ScrollPosition listIn(WidgetTester tester, Finder of) => tester
    .state<ScrollableState>(
      find.descendant(of: of, matching: find.byType(Scrollable)).first,
    )
    .position;

/// Una colonna al centro con un elenco lungo di righe che si toccano.
Future<void> pumpColumn(
  WidgetTester tester, {
  required void Function(int row) onTap,
  Size size = tablet,
  bool reverse = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ContentWidth(
          child: ListView.builder(
            reverse: reverse,
            itemCount: 200,
            itemBuilder: (_, i) =>
                ListTile(title: Text('Riga $i'), onTap: () => onTap(i)),
          ),
        ),
      ),
    ),
  );
}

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

  testWidgets('Tablet: la Home si scorre anche dai lati e lo stadio arriva ai '
      'bordi, con il contenuto sempre in colonna', (tester) async {
    await startApp(tester, size: tablet);
    final home = find.byType(HomePage);
    expect(tester.getSize(home).width, ContentWidth.maxWidth);
    final stadium = tester.getRect(find.byType(StadiumBackdrop));
    expect(stadium.left, 0);
    expect(stadium.right, tablet.width);

    final list = listIn(tester, home);
    expect(list.pixels, 0);
    await tester.dragFrom(Offset(tablet.width - 8, 700), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(list.pixels, greaterThan(100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tablet: la testata del Club e le fasce delle altre pagine '
      'arrivano ai bordi', (tester) async {
    await startApp(tester, size: tablet);
    await goToPath(tester, '/club');
    final stadium = tester.getRect(find.byType(StadiumBackdrop));
    expect(stadium.left, 0);
    expect(stadium.right, tablet.width);

    void expectWideBand() {
      final band = find.byType(WideBand);
      final color = tester.getRect(
        find.descendant(of: band, matching: find.byType(DecoratedBox)).first,
      );
      expect(color.left, 0);
      expect(color.right, tablet.width);
      // Il contenuto resta nella colonna.
      expect(tester.getSize(band).width, ContentWidth.maxWidth);
    }

    await goToPath(tester, '/presenze');
    expectWideBand();
    await goToPath(tester, '/formazione');
    expectWideBand();
    await goToPath(tester, '/chat');
    await tester.tap(find.text('Generale'));
    await tester.pumpAndSettle();
    expect(find.text('Scrivi un messaggio'), findsOneWidget);
    expectWideBand();
    expect(tester.takeException(), isNull);
  });

  testWidgets('PC: la rotella scorre la Home anche con il mouse di lato', (
    tester,
  ) async {
    await startApp(tester);
    final list = listIn(tester, find.byType(HomePage));
    final mouse = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(Offset(laptop.width - 20, 400));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    await tester.pumpAndSettle();
    expect(list.pixels, 120);
  });

  testWidgets('I lati scorrono e basta: un tocco lì non apre la riga accanto', (
    tester,
  ) async {
    final tapped = <int>[];
    await pumpColumn(tester, onTap: tapped.add);
    final list = listIn(tester, find.byType(ContentWidth));

    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    expect(tapped, isEmpty);

    // Il dito lanciato fa correre l'elenco, come al centro.
    await tester.flingFrom(const Offset(10, 800), const Offset(0, -300), 2000);
    await tester.pumpAndSettle();
    expect(list.pixels, greaterThan(500));

    // Un tocco ferma l'elenco che corre.
    await tester.flingFrom(const Offset(10, 800), const Offset(0, -300), 2000);
    await tester.pump(const Duration(milliseconds: 100));
    final finger = await tester.startGesture(const Offset(10, 400));
    await tester.pump(const Duration(milliseconds: 20));
    final stopped = list.pixels;
    await tester.pump(const Duration(milliseconds: 300));
    expect(list.pixels, stopped);
    await finger.up();
    await tester.pumpAndSettle();
    expect(tapped, isEmpty);

    // Nella colonna i tocchi restano delle righe.
    await tester.tapAt(const Offset(400, 100));
    expect(tapped, hasLength(1));
  });

  testWidgets('Un elenco che parte dal fondo (la chat) segue il dito anche di '
      'lato', (tester) async {
    await pumpColumn(tester, onTap: (_) {}, reverse: true);
    final list = listIn(tester, find.byType(ContentWidth));
    await tester.dragFrom(const Offset(10, 300), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(list.pixels, greaterThan(100));

    final before = list.pixels;
    final mouse = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(const Offset(810, 300));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -50)));
    await tester.pumpAndSettle();
    expect(list.pixels, before + 50);
  });

  testWidgets('Girando un tablet piccolo la pagina resta dove era', (
    tester,
  ) async {
    await pumpColumn(tester, onTap: (_) {}, size: const Size(600, 960));
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    final before = listIn(tester, find.byType(ContentWidth)).pixels;
    expect(before, greaterThan(300));

    await resize(tester, const Size(960, 600));
    expect(listIn(tester, find.byType(ContentWidth)).pixels, before);
  });

  testWidgets(
    'Club: quattro tessere per riga dove ci stanno, due sui telefoni',
    (tester) async {
      Future<int> perRow(Size size) async {
        await resize(tester, size);
        final tops = [
          for (final e in find.byType(ClubTile).evaluate())
            tester.getTopLeft(find.byWidget(e.widget)).dy,
        ];
        return tops.where((y) => y == tops.first).length;
      }

      await startApp(tester, size: const Size(390, 1400));
      await goToPath(tester, '/club');
      expect(await perRow(const Size(390, 1400)), 2);
      // Otto tessere: tre per riga ne lascerebbero due da sole.
      expect(await perRow(const Size(600, 1400)), 2);
      expect(await perRow(tablet), 4);
      expect(await perRow(const Size(1366, 1000)), 4);
      expect(tester.takeException(), isNull);
    },
  );
}
