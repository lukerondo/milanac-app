import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/carta/mini_card.dart';
import 'package:milanac/features/carte/special_cards_repository.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/rosa_header.dart';
import 'package:milanac/shared/ui.dart';

import 'helpers.dart';
import 'home_test.dart';

Member _member(String id, int? overall, String? position) => Member(
  id: id,
  displayName: id,
  role: ClubRole.giocatore,
  joinedAt: DateTime(2025),
  overall: overall,
  fieldPosition: position,
);

Finder _header(String text) =>
    find.descendant(of: find.byType(RosaHeader), matching: find.text(text));

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test(
    'La media è quella dei numeri sulle carte e salta chi non è valutato',
    () {
      final members = [
        _member('a', 80, 'ATT'),
        _member('b', 71, 'POR'),
        _member('c', null, 'DC'),
      ];
      expect(averageOverall(members, const {}), 76); // 75,5
      final special = {
        'a': SpecialCard(
          id: 's',
          playerId: 'a',
          kind: CardSpecial.neroOro,
          reparto: 'ATT',
          startsAt: DateTime(2026),
          endsAt: DateTime(2027),
        ),
      };
      expect(averageOverall(members, special), 78); // 80 + 5 e 71
      expect(averageOverall([members.last], const {}), isNull);
      expect(averageOverall(const [], const {}), isNull);
    },
  );

  testWidgets(
    'Rosa: valutazione della squadra e reparti separati, dall\'attacco '
    'alla porta',
    (tester) async {
      await startAppAt(tester, todayAt(17));
      // Alta quanto basta per avere in vista tutti i reparti.
      tester.view.physicalSize = const Size(700, 2200);
      tester.view.devicePixelRatio = 1;
      await goToSection(tester, 'Rosa completa');

      // 91, 87, 62, 82 e 75 sulle carte.
      expect(_header('79'), findsOneWidget);
      expect(find.text('VALUTAZIONE CLUB'), findsOneWidget);
      expect(find.text('5 giocatori'), findsOneWidget);
      final tops = [
        for (final r in ['ATTACCO', 'CENTROCAMPO', 'DIFESA', 'PORTA'])
          tester.getTopLeft(find.text(r)).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(find.text('SENZA RUOLO'), findsNothing);

      // La squadra scelta cambia la valutazione: il Futuro ha Neri (75) e Verdi (62).
      await tester.tap(find.widgetWithText(FilterPill, 'FUTURO · 2'));
      await tester.pumpAndSettle();
      expect(find.text('VALUTAZIONE ${Team.futuro.short}'), findsOneWidget);
      expect(_header('69'), findsOneWidget);
      expect(find.text('ATTACCO'), findsNothing);
      // Un reparto senza giocatori non c'è.
      expect(_header('ATT'), findsNothing);
      expect(_header('POR'), findsOneWidget);
      await tester.tap(_header('CEN'));
      await tester.pumpAndSettle();
      expect(find.byType(MiniCard), findsOneWidget);
      // Cambiando squadra il reparto resta scelto, se c'è.
      await tester.tap(find.widgetWithText(FilterPill, 'Tutte · 5'));
      await tester.pumpAndSettle();
      expect(find.byType(MiniCard), findsNWidgets(2));
      expect(find.text('CENTROCAMPO'), findsOneWidget);
      await tester.tap(_header('ATT'));
      await tester.pumpAndSettle();
      expect(find.byType(MiniCard), findsOneWidget);
      await tester.tap(find.widgetWithText(FilterPill, 'FUTURO · 2'));
      await tester.pumpAndSettle();
      expect(find.byType(MiniCard), findsNWidgets(2));
    },
  );

  testWidgets('Rosa: sul telefono la ricerca parte dall\'alto e la testata le '
      'lascia il posto', (tester) async {
    await startAppAt(tester, todayAt(17));
    await goToSection(tester, 'Rosa completa');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Cerca nella rosa'));
    await tester.pumpAndSettle();
    expect(find.byType(RosaHeader), findsNothing);
    await tester.enterText(find.byType(TextField), 'verdi');
    await tester.pumpAndSettle();
    expect(find.text('PAOLO VERDI').hitTestable(), findsOneWidget);
    expect(find.byType(MiniCard), findsOneWidget);

    await tester.tap(find.byTooltip('Chiudi la ricerca'));
    await tester.pumpAndSettle();
    expect(find.byType(RosaHeader), findsOneWidget);
    expect(find.text('MARCO ROSSI'), findsOneWidget);
  });
}
