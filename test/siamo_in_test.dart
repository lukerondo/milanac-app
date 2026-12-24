import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/local_flags.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/presenze/attendance_repository.dart';
import 'package:milanac/features/presenze/squad_count.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/shared/faces.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

final _monday = DateTime(2026, 10, 12);

AttendanceEntry _answer(
  String id, [
  AttendanceStatus status = AttendanceStatus.presente,
]) => AttendanceEntry(playerId: id, date: _monday, status: status);

/// Una squadra di [size] giocatori, i primi [here] presenti; io sono l'ultimo della rosa.
SquadCount _squad(int size, {required int here, bool me = false}) => SquadCount(
  team: Team.milanac,
  day: _monday,
  now: italyAt(2026, 10, 12, 17),
  members: [
    for (var i = 0; i < size; i++)
      Member(
        id: '$i',
        displayName: 'Giocatore $i',
        role: ClubRole.giocatore,
        joinedAt: _monday,
      ),
  ],
  answers: {
    for (var i = 0; i < here; i++) '$i': _answer('$i'),
    if (me) '${size - 1}': _answer('${size - 1}'),
  },
  myId: '${size - 1}',
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('undici maglie, piene quanti ci sono; la mia si vede sempre', () {
    int full(SquadCount s) => s.jerseys.where((j) => j.status != null).length;
    expect(_squad(16, here: 7).jerseys.length, 11);
    expect(full(_squad(16, here: 7)), 7);
    // Siamo in 15: la mia resta tra le undici.
    final many = _squad(16, here: 14, me: true).jerseys;
    expect(many.length, 11);
    expect(many.where((j) => j.mine).length, 1);
    // Una squadra di nove è al completo in nove.
    expect(_squad(9, here: 9).jerseys.length, 9);
    expect(full(_squad(9, here: 9)), 9);
  });

  testWidgets('Home e Presenze dicono quanti siamo e chi c\'è', (tester) async {
    await startAppAt(tester, italyAt(2026, 10, 12, 17));
    expect(find.text('PER ORA UNO'), findsOneWidget);
    expect(find.text('C\'è Marco Rossi'), findsOneWidget);
    expect(find.text('3 senza risposta'), findsOneWidget);
    expect(find.text('Ancora 3 per esserci tutti'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Presente'));
    await tester.pumpAndSettle();
    expect(find.text('SIAMO IN 2'), findsOneWidget);
    expect(find.text('Con te: Marco Rossi'), findsOneWidget);
    expect(tester.widget<Faces>(find.byType(Faces)).members.length, 2);

    await goToSection(tester, 'Presenze');
    expect(find.text('SIAMO IN 2'), findsOneWidget);
    expect(find.text('Con te: Marco Rossi'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^Siamo in 2. 1 presente, 1 in ritardo')),
      findsOneWidget,
    );
  });

  testWidgets('la squadra al completo si festeggia una volta sola', (
    tester,
  ) async {
    var vibrations = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.arguments == 'HapticFeedbackType.mediumImpact') vibrations++;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final container = await startAppAt(tester, italyAt(2026, 10, 12, 17));
    final flags = container.read(localFlagsProvider) as MemoryFlags;
    final repo = container.read(attendanceRepositoryProvider);
    await repo.save(_answer('p3'));
    await repo.save(_answer('p4'));
    await tester.pumpAndSettle();
    expect(find.text('AL COMPLETO'), findsNothing);
    expect(flags.values['al_completo_milanac'], isNull);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Presente'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('SIAMO IN 4'), findsOneWidget);
    expect(find.text('AL COMPLETO'), findsOneWidget);
    // Prima il timbro della risposta, poi la festa.
    expect(vibrations, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(vibrations, 2);
    expect(flags.values['al_completo_milanac'], '2026-10-12');

    // In Presenze, la stessa sera, niente seconda festa.
    await goToSection(tester, 'Presenze');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('AL COMPLETO'), findsOneWidget);
    expect(vibrations, 2);
  });

  testWidgets('con le animazioni spente niente si muove', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final container = await startAppAt(tester, italyAt(2026, 10, 12, 17));
    final repo = container.read(attendanceRepositoryProvider);
    for (final id in ['demo', 'p3', 'p4']) {
      await repo.save(_answer(id));
    }
    await tester.pumpAndSettle();
    expect(find.text('AL COMPLETO'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1700));
    await tester.pump();
    expect(
      (container.read(
        localFlagsProvider,
      ) as MemoryFlags).values['al_completo_milanac'],
      isNull,
    );
  });
}
