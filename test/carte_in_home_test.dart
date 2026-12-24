import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/features/carta/carta_page.dart';
import 'package:milanac/features/carta/mini_card.dart';
import 'package:milanac/features/carte/carte_speciali_page.dart';
import 'package:milanac/features/carte/special_cards_repository.dart';
import 'package:milanac/features/carte/week_strip.dart';

import 'home_test.dart';

SpecialCard _card(String player, String reparto, DateTime from) => SpecialCard(
  id: player,
  playerId: player,
  kind: CardSpecial.neroOro,
  reparto: reparto,
  startsAt: from,
  endsAt: from.add(const Duration(days: 7)),
);

/// La Home con le carte di Rossi (attacco) e di chi guarda (centrocampo), uscite [ago] fa.
Future<void> _home(WidgetTester tester, Duration? ago) async {
  final now = todayAt(17);
  await startAppAt(
    tester,
    now,
    overrides: [
      specialCardsProvider.overrideWith(
        (ref) => Stream.value([
          if (ago != null) ...[
            _card('p2', 'ATT', now.subtract(ago)),
            _card('demo', 'CEN', now.subtract(ago)),
          ],
        ]),
      ),
    ],
  );
  tester.view.physicalSize = const Size(400 * 3, 2200 * 3);
  await tester.pumpAndSettle();
}

final _inStrip = find.descendant(
  of: find.byType(WeekStrip),
  matching: find.byType(MiniCard),
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets('Home: le carte appena uscite, la propria per prima; un tocco '
      'apre la carta e "Tutte" le Carte speciali', (tester) async {
    await _home(tester, const Duration(hours: 20));
    expect(tester.widgetList<MiniCard>(_inStrip).map((c) => c.member.id), [
      'demo',
      'p2',
    ]);
    expect(find.text('TUA'), findsOneWidget);

    await tester.tap(_inStrip.last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<PlayerCardPage>(find.byType(PlayerCardPage)).memberId,
      'p2',
    );
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tutte'));
    await tester.pumpAndSettle();
    expect(find.byType(CarteSpecialiPage), findsOneWidget);
  });

  testWidgets('Home: dopo due giorni la striscia non c\'è più, e nemmeno senza '
      'carte', (tester) async {
    await _home(tester, const Duration(hours: 49));
    expect(find.text('CARTE DELLA SETTIMANA'), findsNothing);
  });

  testWidgets('Home: senza carte speciali niente striscia', (tester) async {
    await _home(tester, null);
    expect(find.text('CARTE DELLA SETTIMANA'), findsNothing);
  });
}
