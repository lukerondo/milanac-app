import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/carta/live_card.dart';
import 'package:milanac/features/carta/mini_card.dart';
import 'package:milanac/features/carte/card_stage.dart';
import 'package:milanac/features/carte/special_cards_repository.dart';
import 'package:milanac/features/risultati/match_detail_page.dart';
import 'package:milanac/features/rosa/member.dart';

import 'helpers.dart';
import 'home_test.dart';

final _now = DateTime(2026, 10, 10, 17);

SpecialCard _card(
  String id,
  String player,
  CardSpecial kind,
  String reparto, {
  String? reason,
}) => SpecialCard(
  id: id,
  playerId: player,
  kind: kind,
  reparto: reparto,
  reason: reason,
  startsAt: _now,
  endsAt: _now.add(const Duration(days: 7)),
);

Member _member(String id, String name) => Member(
  id: id,
  displayName: name,
  role: ClubRole.giocatore,
  joinedAt: _now,
  overall: 80,
  fieldPosition: 'ATT',
);

Future<void> _show(
  WidgetTester tester,
  List<SpecialCard> cards, {
  bool still = false,
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: Scaffold(
              body: SpecialCardsStage(
                cards: cards,
                members: {
                  'a': _member('a', 'Marco Rossi'),
                  'b': _member('b', 'Luca Bianchi'),
                },
                title: 'Questa settimana',
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Il riflesso sta passando sulla carta al centro.
bool _shining(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((w) => w.painter)
    .whereType<CardShinePainter>()
    .any((p) => p.sweep != null);

class _NoCards extends SpecialCardsRepository {
  @override
  Stream<List<SpecialCard>> watchAll() => Stream.value(const []);
  @override
  Future<int> assign(match, awards) async => 0;
  @override
  Future<void> delete(String id) async {}
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('sul palco le blu stanno in mezzo, con le nero/oro ai lati', () {
    final order = stageOrder([
      _card('por', 'b', CardSpecial.blu, 'POR'),
      _card('dif', 'b', CardSpecial.neroOro, 'DIF'),
      _card('cen', 'a', CardSpecial.neroOro, 'CEN'),
      _card('att', 'a', CardSpecial.neroOro, 'ATT'),
    ]);
    expect([for (final c in order) c.id], ['att', 'cen', 'por', 'dif']);
  });

  testWidgets('Chi ha due carte nella stessa settimana le vede tutte e due, '
      'ognuna con il suo colore', (tester) async {
    await _show(tester, [
      _card('oro', 'a', CardSpecial.neroOro, 'ATT'),
      _card('blu', 'a', CardSpecial.blu, 'ATT', reason: 'Tripletta contro X'),
    ]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final semantics = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel('Marco Rossi, 85, carta blu elettrico'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Marco Rossi, 85, carta nero e oro'),
      findsOneWidget,
    );
    expect(find.text('BLU ELETTRICO · ATT'), findsOneWidget);
    expect(find.text('Tripletta contro X'), findsOneWidget);
    expect(find.bySemanticsLabel('Carta 2 di 2'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Il riflesso passa una volta sola su chi arriva al centro; con '
      '"riduci animazioni" mai', (tester) async {
    final cards = [
      _card('1', 'a', CardSpecial.neroOro, 'ATT'),
      _card('2', 'b', CardSpecial.neroOro, 'DIF'),
    ];
    await _show(tester, cards);
    await tester.pump(const Duration(milliseconds: 300));
    expect(_shining(tester), isTrue);
    await tester.pumpAndSettle();
    expect(_shining(tester), isFalse);
    // Ferma: niente animazioni che girano da sole.
    await tester.pump(const Duration(seconds: 20));
    expect(tester.binding.hasScheduledFrame, isFalse);
    // Un tocco sulla carta di lato la porta al centro, e il riflesso ripassa lì.
    await tester.tap(find.text('LUCA BIANCHI'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('NERO/ORO · DIF'), findsOneWidget);
    expect(_shining(tester), isTrue);
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await _show(tester, cards, still: true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(_shining(tester), isFalse);
    await tester.tap(find.text('LUCA BIANCHI'));
    await tester.pump();
    expect(find.text('NERO/ORO · DIF'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('Sul computer si passa da una carta all\'altra con le frecce e '
      'cambiando la larghezza si resta sulla stessa', (tester) async {
    await _show(tester, [
      _card('1', 'a', CardSpecial.neroOro, 'ATT'),
      _card('2', 'b', CardSpecial.neroOro, 'DIF'),
    ], width: 1280);
    await tester.pumpAndSettle();
    expect(find.text('NERO/ORO · ATT'), findsOneWidget);
    await tester.tap(find.byTooltip('Carta successiva'));
    await tester.pumpAndSettle();
    expect(find.text('NERO/ORO · DIF'), findsOneWidget);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.text('NERO/ORO · DIF'), findsOneWidget);
    // La carta al centro è davvero al centro, a tutta grandezza.
    final card = tester.getRect(find.widgetWithText(MiniCard, 'LUCA BIANCHI'));
    expect(card.center.dx, closeTo(195, .5));
    expect(card.width, closeTo(184, .5));
    // Sul telefono si scorre: niente frecce.
    expect(find.byTooltip('Carta successiva'), findsNothing);
  });

  testWidgets('Senza carte in corso: tre carte senza nome e, per il Direttivo, '
      'il pulsante per assegnarle', (tester) async {
    await startAppAt(
      tester,
      todayAt(17),
      overrides: [specialCardsRepositoryProvider.overrideWithValue(_NoCards())],
    );
    await goToSection(tester, 'Carte speciali');
    expect(find.byType(BlankCard), findsNWidgets(3));
    expect(find.text('NESSUN PREMIATO, PER ORA'), findsOneWidget);
    expect(find.text('Si assegnano dopo la prossima partita.'), findsOneWidget);
    await tester.tap(find.text("Assegna quelle dell'ultima partita"));
    await tester.pumpAndSettle();
    expect(find.byType(MatchDetailPage), findsOneWidget);
  });
}
