import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/direttivo/control_room.dart';
import 'package:milanac/shared/ui.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;
import 'layout_pc_test.dart' show startApp;

/// L'app demo su un telefono largo [width] punti, con il testo ingrandito [text] volte.
/// Sempre lo stesso giorno (lunedì 12 ottobre 2026, alle 20): la Home cambia con le feste e
/// con le partite vicine, e quello che si misura deve esserci.
Future<void> startPhone(
  WidgetTester tester, {
  required double text,
  double width = 360,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await startApp(
    tester,
    size: Size(width, width == 320 ? 640 : 780),
    now: italyAt(2026, 10, 12, 20),
  );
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

/// Quante righe occupa.
double lines(WidgetTester tester, Finder text) {
  final p = tester.renderObject<RenderParagraph>(text);
  return p.size.height / p.getMaxIntrinsicHeight(double.infinity);
}

void expectOneLine(WidgetTester tester, Finder text) {
  expectWhole(tester, text);
  expect(lines(tester, text), closeTo(1, .01), reason: '$text');
}

/// Tutti i testi dentro [box] vanno a capo tra una parola e l'altra, mai a metà parola.
void expectWholeWords(WidgetTester tester, Finder box) {
  final texts = find.descendant(of: box, matching: find.byType(RichText));
  expect(texts, findsWidgets);
  for (final p in tester.renderObjectList<RenderParagraph>(texts)) {
    expect(
      p.size.width,
      greaterThanOrEqualTo(p.getMinIntrinsicWidth(double.infinity) - .5),
      reason: p.text.toPlainText(),
    );
  }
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

  testWidgets('Testo doppio: nomi, giorni e pulsanti non si spezzano', (
    tester,
  ) async {
    await startPhone(tester, text: 2);
    Future<void> show(Finder f) async {
      await tester.scrollUntilVisible(
        f,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    }

    await show(find.text('Calendario'));
    expectOneLine(tester, find.text('Formazione'));
    expectOneLine(tester, find.text('Calendario'));

    await goToPath(tester, '/partite?scheda=calendario');
    final day = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          RegExp(r'^\d{2}$').hasMatch(w.data ?? '') &&
          w.style?.fontFamily == sportFont,
    );
    final event = find.text('Allenamento schemi calci piazzati');
    await show(event);
    expectOneLine(
      tester,
      find.descendant(
        of: find.ancestor(of: event, matching: find.byType(InkWell)).first,
        matching: day,
      ),
    );

    await goToPath(tester, '/partita/m1');
    expectOneLine(tester, find.text('MILANAC'));
    expectWhole(tester, find.text('DINAMO PIXEL'));
    expect(lines(tester, find.text('DINAMO PIXEL')), closeTo(2, .01));
    expectWhole(tester, find.text("Rossi 52' 67'"));
  });

  testWidgets('Testo doppio: la serata nella Sala Direttivo ha le parole '
      'intere', (tester) async {
    await startPhone(tester, text: 2);
    await goToPath(tester, '/direttivo');
    expectWholeWords(tester, find.byType(TonightCard));
    // I quattro numeri: due per riga.
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('Ci sono'), top('In ritardo'));
    expect(top('Assenti'), greaterThan(top('Ci sono')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Testo doppio: le cifre del conto alla rovescia restano intere', (
    tester,
  ) async {
    final now = italyAt(2026, 12, 21, 18, 54);
    final container = await startAppAt(tester, now);
    await container
        .read(eventsRepositoryProvider)
        .save(
          ClubEvent(
            id: '',
            type: EventType.torneo,
            title: 'Coppa vs Lupi Grigi',
            startsAt: DateTime.utc(2026, 12, 21, 21, 30),
          ),
        );
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    for (final digits in ['02', '36', '00']) {
      expectOneLine(tester, find.text(digits));
    }
  });

  testWidgets('Password nuova: si legge che servono almeno 8 caratteri', (
    tester,
  ) async {
    await startPhone(tester, text: 1);
    await goToPath(tester, '/impostazioni');
    await scrollAndTap(tester, find.text('Cambia password'));
    expectWhole(tester, find.text('Nuova password'));
    expectWhole(tester, find.text('Almeno 8 caratteri'));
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

  testWidgets('Rosa e squadre a 320 punti con il testo doppio: il titolo e la '
      'voce per il gestionale si leggono interi', (tester) async {
    await startPhone(tester, text: 2, width: 320);
    await goToPath(tester, '/direttivo/rosa');
    expectOneLine(tester, find.text('ROSA E SQUADRE'));
    await tester.tap(find.byTooltip('Altre azioni'));
    await tester.pumpAndSettle();
    final item = find.byType(PopupMenuItem<VoidCallback>);
    expectWholeWords(tester, item);
    final box = tester.getRect(item);
    expect(box.left, greaterThanOrEqualTo(0));
    expect(box.right, lessThanOrEqualTo(320));
    expect(box.bottom, lessThanOrEqualTo(640));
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
