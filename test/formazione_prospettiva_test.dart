import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/formazione/formation_repository.dart';
import 'package:milanac/features/formazione/modules.dart';
import 'package:milanac/features/formazione/perspective_pitch.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';

import 'helpers.dart';
import 'home_test.dart' show startAppAt, todayAt;

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('Prospettiva: in fondo il campo è più stretto e le righe più fitte', () {
    const size = Size(320, 400);
    const p = PitchPerspective(size);
    final farL = p.project(0, 0), farR = p.project(1, 0);
    final nearL = p.project(0, 1), nearR = p.project(1, 1);
    expect(
      farR.dx - farL.dx,
      closeTo((nearR.dx - nearL.dx) / PitchPerspective.ratio, .001),
    );
    expect(farL.dy, PitchPerspective.topPad);
    expect(nearL.dy, size.height - PitchPerspective.bottomPad);
    // La metà campo sta sopra la metà dello schermo: la parte lontana si schiaccia.
    expect(p.project(.5, .5).dy, lessThan((farL.dy + nearL.dy) / 2));
    // Centrato, simmetrico.
    expect(p.project(.5, .3).dx, size.width / 2);
    expect(p.nearness(0), closeTo(0, 1e-9));
    expect(p.nearness(1), closeTo(1, 1e-9));
    expect(PitchPerspective.cardScaleAt(0), .7);
    expect(PitchPerspective.cardScaleAt(1), 1);
  });

  testWidgets('Formazione in prospettiva: mini carte in piedi, più grandi '
      'davanti e sopra quelle in fondo', (tester) async {
    await startAppAt(tester, todayAt(17));
    await goToSection(tester, 'Formazione');
    await tester.tap(find.text('Prepara la formazione'));
    await tester.pumpAndSettle();

    Rect cardOf(String label) => tester.getRect(
      find
          .ancestor(of: find.text(label), matching: find.byType(FittedBox))
          .last,
    );
    final keeper = cardOf('1 Neri'), striker = cardOf('9 Rossi');
    // Il portiere è vicino (in basso, più grande), l'attaccante in fondo.
    expect(keeper.top, greaterThan(striker.top));
    expect(keeper.height, greaterThan(striker.height));
    // Le carte vicine sono disegnate dopo: coprono quelle in fondo.
    final stackOrder = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .toList();
    expect(
      stackOrder.indexOf('1 Neri'),
      greaterThan(stackOrder.indexOf('9 Rossi')),
    );
    // Toccare la carta apre la scelta del giocatore, come prima.
    await tester.tap(find.text('9 Rossi'));
    await tester.pumpAndSettle();
    expect(find.text('Libera la posizione'), findsOneWidget);
  });

  testWidgets('Formazione pubblicata: nessuna carta copre il nome di un altro, '
      'nemmeno la propria, più grande', (tester) async {
    const names = [
      ...['Alfa', 'Bravo', 'Carlo', 'Delta', 'Echi'],
      ...['Fermi', 'Golfo', 'Hotel', 'India', 'Lima'],
    ];
    final squad = [
      for (final (i, name) in names.indexed)
        Member(
          id: 'x$i',
          displayName: name,
          role: ClubRole.giocatore,
          joinedAt: DateTime(2025),
        ),
    ];
    final formations = _Published();
    final container = await startAppAt(
      tester,
      todayAt(17),
      overrides: [
        rosaRepositoryProvider.overrideWithValue(
          DemoRosaRepository(extraMembers: squad),
        ),
        formationRepositoryProvider.overrideWithValue(formations),
      ],
    );
    await goToSection(tester, 'Formazione');

    for (final width in [360.0, 390.0]) {
      tester.view.physicalSize = Size(width * 3, 780 * 3);
      for (final module in formationModules.keys) {
        for (var me = 0; me < 11; me++) {
          // Chi guarda ("10 Direttivo" sulla carta) gioca nel posto [me].
          final players = {
            for (var i = 0; i < 11; i++)
              i: i == me ? 'demo' : 'x${i > me ? i - 1 : i}',
          };
          formations.current = Formation(
            id: 'f',
            module: module,
            players: players,
            publishedAt: todayAt(17).toUtc(),
            publishedModule: module,
            publishedPlayers: players,
          );
          container.invalidate(formationProvider(Team.milanac));
          await tester.pumpAndSettle();

          Finder label(int i) =>
              find.text(i == me ? '10 Direttivo' : names[i > me ? i - 1 : i]);
          // Il bordo della carta com'è sullo schermo, ingrandimento compreso.
          Rect card(int i) => tester.getRect(
            find
                .ancestor(of: label(i), matching: find.byType(DecoratedBox))
                .first,
          );
          final slots = formationModules[module]!;
          for (var under = 0; under < 11; under++) {
            final name = tester.getRect(label(under));
            for (var over = 0; over < 11; over++) {
              // Le carte vicine (più in basso) si disegnano sopra.
              if (slots[over].y <= slots[under].y) continue;
              final hidden = name.intersect(card(over));
              expect(
                hidden.width > name.width / 3 &&
                    hidden.height > name.height / 2,
                isFalse,
                reason:
                    '$module a $width punti: il ${slots[over].label} copre il '
                    'nome del ${slots[under].label}, chi guarda è '
                    '${slots[me].label}',
              );
            }
          }
        }
      }
    }
  });
}

/// Una formazione già pubblicata, quella che vuole il test.
class _Published extends DemoFormationRepository {
  Formation current = const Formation();

  @override
  Future<Formation> loadCurrent(Team team) async => current;
}
