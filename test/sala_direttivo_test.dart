import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/club_break.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/direttivo/control_room.dart';
import 'package:milanac/features/direttivo/direttivo_todo.dart';
import 'package:milanac/features/formazione/formation_repository.dart';
import 'package:milanac/features/moderazione/reports_page.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/presenze/attendance_repository.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';
import 'package:milanac/shared/faces.dart';
import 'package:milanac/shared/shared_links.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

/// Lunedì 9 novembre 2026: allenamento, nessuna festa vicina.
final _monday = DateTime(2026, 11, 9);

Future<ProviderContainer> _open(WidgetTester tester, {DateTime? now}) async {
  final container = await startAppAt(tester, now ?? italyAt(2026, 11, 9, 17));
  await goToSection(tester, 'Sala Direttivo');
  return container;
}

Future<void> _answer(
  ProviderContainer container,
  String playerId,
  AttendanceStatus status,
) => container
    .read(attendanceRepositoryProvider)
    .save(AttendanceEntry(playerId: playerId, date: _monday, status: status));

/// Il riquadro di stasera come lo legge un lettore di schermo.
String _spoken(WidgetTester tester) =>
    tester.getSemantics(find.byType(TonightCard)).label.replaceAll('\n', ' ');

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets('In cima chi c\'è stasera, con i numeri e i volti', (
    tester,
  ) async {
    final container = await _open(tester);
    final handle = tester.ensureSemantics();
    expect(find.text('ALLENAMENTO'), findsOneWidget);
    expect(find.text('21:30'), findsOneWidget);
    expect(_spoken(tester), contains('Senza risposta'));

    // Rispondono in due: numeri e volti cambiano subito.
    await _answer(container, 'p3', AttendanceStatus.presente);
    await _answer(container, 'p4', AttendanceStatus.assente);
    await tester.pumpAndSettle();
    final faces = tester.widget<Faces>(
      find.descendant(
        of: find.byType(TonightCard),
        matching: find.byType(Faces),
      ),
    );
    expect(faces.members.map((m) => m.id), contains('p3'));
    expect(faces.members.map((m) => m.id), isNot(contains('p4')));

    await tester.tap(find.byType(TonightCard));
    await tester.pumpAndSettle();
    expect(find.text('PRESENZE DI STASERA'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('Le due squadre fanno cose diverse: una riga per squadra', (
    tester,
  ) async {
    final container = await _open(tester);
    await container
        .read(eventsRepositoryProvider)
        .save(
          ClubEvent(
            id: '',
            type: EventType.torneo,
            title: 'FVPA – 3ª giornata vs Orsi',
            team: Team.futuro,
            startsAt: DateTime.utc(2026, 11, 9, 22),
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('MILANAC – ALLENAMENTO'), findsOneWidget);
    expect(find.text('21:30'), findsOneWidget);
    expect(find.text('MILANAC FUTURO – ORSI'), findsOneWidget);
    expect(find.text('22:00'), findsOneWidget);
  });

  testWidgets('Senza serata dice quando si riprende', (tester) async {
    // Sabato.
    final container = await _open(tester, now: italyAt(2026, 11, 7, 17));
    expect(find.text('STASERA RIPOSO'), findsOneWidget);
    expect(
      find.text('Si torna in campo lunedì 9 novembre alle 21:30.'),
      findsOneWidget,
    );
    expect(find.text('Stasera non servono'), findsOneWidget);

    // In pausa, e senza partite in calendario: si riprende quando finisce.
    final events = container.read(eventsRepositoryProvider);
    for (final e in container.read(eventsProvider).value!) {
      await events.delete(e.id);
    }
    await container
        .read(breaksRepositoryProvider)
        .save(
          ClubBreak(
            startsOn: DateTime(2026, 11, 7),
            endsOn: DateTime(2026, 11, 10),
            reason: 'Lavori in sede',
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('CLUB IN PAUSA'), findsOneWidget);
    expect(
      find.text(
        'Lavori in sede. Si torna in campo mercoledì 11 novembre alle 21:30.',
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Lavori in sede: 7-10 nov'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  });

  testWidgets('La formazione che manca ha il nome della squadra, e si apre '
      'quella', (tester) async {
    final container = await _open(tester);
    expect(find.text('Formazioni da pubblicare'), findsOneWidget);
    final repo = container.read(formationRepositoryProvider);
    await repo.publish(await repo.loadCurrent(Team.milanac));
    container.invalidate(formationProvider(Team.milanac));
    await tester.pumpAndSettle();
    expect(container.read(direttivoTodoProvider).toPublish, [Team.futuro]);
    expect(find.text('Formazioni da pubblicare'), findsNothing);
    await tester.tap(find.text('Formazione del FUTURO da pubblicare'));
    await tester.pumpAndSettle();
    expect(find.text('FORMAZIONI'), findsOneWidget);
    // Il Futuro della demo: Neri in porta.
    expect(find.text('1 Neri'), findsOneWidget);
  });

  testWidgets('Quello che è a zero sta in fondo; se non c\'è altro, tutto a '
      'posto', (tester) async {
    final container = await _open(tester);
    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(
      top('Senza risposta stasera'),
      lessThan(top('Formazioni da pubblicare')),
    );
    expect(find.text('Tutto a posto per stasera'), findsNothing);

    // Rispondono tutti: la voce scende sotto le altre, spenta, ma si apre ancora.
    for (final m in container.read(rosaProvider).value!) {
      await _answer(container, m.id, AttendanceStatus.presente);
    }
    await tester.pumpAndSettle();
    expect(container.read(direttivoTodoProvider).missing, 0);
    expect(
      top('Senza risposta stasera'),
      greaterThan(top('Formazioni da pubblicare')),
    );

    final formations = container.read(formationRepositoryProvider);
    for (final t in Team.values) {
      await formations.publish(await formations.loadCurrent(t));
      container.invalidate(formationProvider(t));
    }
    final links = container.read(sharedLinksRepositoryProvider);
    for (final l
        in container.read(sharedLinksProvider(LinkCategory.video)).value!) {
      if (!l.isPublished) await links.delete(l.id);
    }
    await tester.pumpAndSettle();
    expect(container.read(direttivoTodoProvider).open, 0);
    expect(find.text('Tutto a posto per stasera'), findsOneWidget);
    await tester.tap(find.text('Senza risposta stasera'));
    await tester.pumpAndSettle();
    expect(find.text('PRESENZE DI STASERA'), findsOneWidget);
  });

  testWidgets('La moderazione si apre anche senza segnalazioni', (
    tester,
  ) async {
    await _open(tester);
    await scrollAndTap(tester, find.text('Moderazione'));
    expect(find.byType(ReportsPage), findsOneWidget);
  });

  testWidgets('La gestione: due riquadri per riga, uno con il testo grande', (
    tester,
  ) async {
    await _open(tester);
    tester.view.physicalSize = const Size(320 * 3, 6000 * 3);
    await tester.pumpAndSettle();
    Rect tile(String title) => tester.getRect(
      find.ancestor(of: find.text(title), matching: find.byType(ManageTile)),
    );
    expect(tile('Nuovo risultato').top, tile('Nuovo evento').top);
    expect(tile('Nuovo risultato').height, tile('Nuovo evento').height);
    expect(tile('Nuovo risultato').left, greaterThan(150));

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tile('Nuovo risultato').top,
      greaterThan(tile('Nuovo evento').bottom),
    );
  });
}
