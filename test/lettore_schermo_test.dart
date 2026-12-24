import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'helpers.dart';
import 'home_test.dart' show startAppAt, weekdayInItalyAt;

/// Quello che dice il lettore di schermo (TalkBack, VoiceOver), nell'ordine in cui si scorre.
List<String> _reading(WidgetTester tester) => [
  for (final SemanticsNode n
      in tester.semantics.simulatedAccessibilityTraversal())
    // Quello che riceve il telefono: con le parti riunite in una voce sola.
    n.getSemanticsData().label.replaceAll('\n', ' '),
];

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets('Home: la domanda della serata si legge subito prima dei suoi '
      'pulsanti, non insieme alla data', (tester) async {
    await startAppAt(tester, weekdayInItalyAt(17));
    final spoken = _reading(tester);
    final question = spoken.indexWhere((s) => s.contains('Ci sei?'));
    expect(question, greaterThan(0), reason: '$spoken');
    expect(spoken[question], startsWith('STASERA'));
    expect(spoken.sublist(question + 1, question + 4), [
      'Presente',
      'In ritardo',
      'Assente',
    ]);
    // Quanti siamo è una voce sua, da aprire: non sta dentro la domanda.
    expect(spoken[question], isNot(contains('Apri le presenze')));
    expect(spoken[question + 4], startsWith('Apri le presenze'));
    // Prima vengono il saluto e l'invito a caricare la foto.
    expect(
      spoken.indexWhere((s) => s.startsWith('CIAO')),
      lessThan(question),
      reason: '$spoken',
    );
  });

  testWidgets('Club: Sala Direttivo, sezioni e Seguici sono voci separate, '
      'nell\'ordine in cui si vedono', (tester) async {
    await startAppAt(tester, weekdayInItalyAt(17));
    await goToSection(tester, 'Club');
    // Tutta la pagina sullo schermo.
    tester.view.physicalSize = const Size(1080, 4200);
    await tester.pumpAndSettle();
    final spoken = _reading(tester);
    int at(String start) => spoken.indexWhere((s) => s.startsWith(start));
    expect(at('Sala Direttivo'), greaterThan(0), reason: '$spoken');
    expect(spoken[at('Sala Direttivo')], isNot(contains('SEGUICI')));
    expect(at('Rosa'), greaterThan(at('Sala Direttivo')), reason: '$spoken');
    expect(at('SEGUICI'), greaterThan(at('Rosa')), reason: '$spoken');
  });

  testWidgets('Chat: il campo vuoto ha il suo nome, una volta sola; poi si '
      'legge quello che si è scritto', (tester) async {
    await startAppAt(tester, weekdayInItalyAt(17));
    await goToPath(tester, '/chat/main');
    List<SemanticsData> named() => [
      for (final n in tester.semantics.simulatedAccessibilityTraversal())
        if (n.getSemanticsData() case final d
            when d.flagsCollection.isTextField || d.label == 'Messaggio')
          d,
    ];
    expect(named().single.flagsCollection.isTextField, isTrue);
    expect(named().single.label, 'Messaggio');
    // Attorno non c'è un secondo punto senza nome dove fermarsi.
    expect([
      for (final n in tester.semantics.simulatedAccessibilityTraversal())
        if (n.getSemanticsData() case final d
            when d.flagsCollection.isFocused != Tristate.none &&
                '${d.label}${d.value}${d.tooltip}'.isEmpty)
          d,
    ], isEmpty);
    await tester.enterText(find.byType(TextField), 'Ci sono');
    await tester.pumpAndSettle();
    expect(named().single.value, 'Ci sono');
  });

  testWidgets('Home: i pulsanti nuovi sono abbastanza grandi', (tester) async {
    await startAppAt(tester, weekdayInItalyAt(17));
    final pill = find.ancestor(
      of: find.text('Carica la foto'),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(pill.first).height, greaterThanOrEqualTo(48));
  });
}
