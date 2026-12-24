import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/club_break.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/chat/chat_repository.dart';
import 'package:milanac/features/formazione/formation_repository.dart';
import 'package:milanac/features/formazione/formazione_page.dart';
import 'package:milanac/features/formazione/lineup_news.dart';
import 'package:milanac/features/formazione/modules.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/presenze/attendance_repository.dart';
import 'package:milanac/shared/ui.dart';

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

/// Lunedì 21 dicembre 2026: serata di allenamento. Nella demo Rossi è già "in ritardo".
DateTime monday(int hour, [int minute = 0]) =>
    italyAt(2026, 12, 21, hour, minute);
final today = DateTime(2026, 12, 21);

const demo = Profile(
  id: 'demo',
  displayName: 'Demo',
  role: ClubRole.giocatore,
  registrationCompleted: true,
);

AttendanceEntry answer(
  String id,
  AttendanceStatus status, {
  bool auto = false,
}) => AttendanceEntry(playerId: id, date: today, status: status, auto: auto);

/// Una formazione pubblicata a [when] dal "server" della demo.
Future<DemoFormationRepository> publishedAt(
  DateTime when, {
  Set<Team> teams = const {Team.milanac},
  Formation Function(Formation f)? change,
}) async {
  final server = DemoFormationRepository(clock: () => when);
  for (final t in teams) {
    final f = await server.loadCurrent(t);
    await server.publish(change == null ? f : change(f));
  }
  return server;
}

/// La scritta in cima alla sezione Formazione o nella Home (in maiuscolo sullo schermo).
Finder strip(String title) => find.descendant(
  of: find.byType(LineupStrip),
  matching: find.text(title.toUpperCase()),
);

/// Chi guarda gioca in [teams].
void playIn(ProviderContainer container, Set<Team> teams) => container
    .read(demoProfileProvider.notifier)
    .update(
      (p) => Profile(
        id: p.id,
        displayName: p.displayName,
        role: p.role,
        teams: teams,
        registrationCompleted: true,
        rulesAcceptedVersion: p.rulesAcceptedVersion,
      ),
    );

/// L'app va in secondo piano e torna.
Future<void> leaveAndComeBack(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}

/// Il server della demo che può non rispondere alle letture, o essere lento a salvare.
class _FlakyFormations extends DemoFormationRepository {
  var offline = false;
  var slow = false;

  @override
  Future<Formation> loadCurrent(Team team) async {
    if (offline) throw Exception('senza rete');
    return super.loadCurrent(team);
  }

  @override
  Future<Formation> save(Formation f) async {
    if (slow) await Future<void>.delayed(const Duration(seconds: 1));
    return super.save(f);
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  group('"Gioco io?"', () {
    const formation = Formation(
      players: {6: 'demo', 9: 'p2'},
      setPieces: {
        SetPiece.rigori: 'p2',
        SetPiece.punizioni: 'demo',
        SetPiece.angoliSinistra: 'demo',
        SetPiece.angoliDestra: 'demo',
      },
    );

    test('titolare: ruolo, modulo e che cosa batte', () {
      final news = LineupNews.of(formation, demo, null)!;
      expect(news.title, 'Sei titolare · CDC');
      expect(news.detail, 'Modulo 4-3-3 · batti punizioni e angoli');
      expect(news.starter, isTrue);
      expect(formation.takesInBrief('p2'), 'rigori');
      expect(formation.takesInBrief('p3'), isNull);
      expect(
        formation
            .withSetPiece(SetPiece.angoliDestra, 'p2')
            .takesInBrief('demo'),
        'punizioni e angoli da sinistra',
      );
      expect(
        LineupNews.of(
          formation.assign(6, null).assign(1, 'demo'),
          demo,
          null,
        )!.detail,
        'Modulo 4-3-3',
      );
    });

    test('non titolare: detto con garbo, senza parlare di panchina', () {
      final news = LineupNews.of(formation.assign(6, null), demo, null)!;
      expect(news.title, 'Stasera non sei tra i titolari');
      expect('${news.title} ${news.detail}', isNot(contains('panchina')));
      expect(news.starter, isFalse);
    });

    test('chi ha detto che non c\'è, e chi non ha risposto', () {
      final bench = formation.assign(6, null);
      const out = AttendanceStatus.assente;
      final said = LineupNews.of(bench, demo, answer('demo', out))!;
      expect(said.title, 'Stasera risulti assente');
      expect(said.detail, isNot(contains('Non hai risposto')));
      final silent = LineupNews.of(
        bench,
        demo,
        answer('demo', out, auto: true),
      )!;
      expect(silent.detail, contains('Non hai risposto entro le 18:30'));
      // Schierato lo stesso: resta titolare, ma lo si avvisa.
      final starter = LineupNews.of(formation, demo, answer('demo', out))!;
      expect(starter.title, 'Sei titolare · CDC');
      expect(starter.detail, contains('risulti assente'));
      // Il ritardo non cambia niente.
      final late = LineupNews.of(
        formation,
        demo,
        answer('demo', AttendanceStatus.ritardo),
      )!;
      expect(late.detail, startsWith('Modulo'));
    });

    test('due squadre: il nome di quella in cui non è titolare; a chi non è '
        'della squadra non dice niente', () {
      const both = Profile(
        id: 'x',
        displayName: 'X',
        role: ClubRole.giocatore,
        teams: {Team.milanac, Team.futuro},
      );
      expect(
        LineupNews.of(formation, both, null)!.title,
        'Non sei tra i titolari di MILANAC',
      );
      const other = Profile(
        id: 'x',
        displayName: 'X',
        role: ClubRole.giocatore,
        teams: {Team.futuro},
      );
      expect(LineupNews.of(formation, other, null), isNull);
    });
  });

  group('Sezione Formazione', () {
    testWidgets(
      'in cima "sei titolare", la propria carta con "TU"; toccando un '
      'compagno si apre la sua carta',
      (tester) async {
        final server = await publishedAt(monday(18));
        await startAppAt(
          tester,
          monday(20),
          overrides: [formationRepositoryProvider.overrideWithValue(server)],
        );
        await goToSection(tester, 'Formazione');
        expect(strip('Sei titolare · CDC'), findsOneWidget);
        expect(
          find.text('Modulo 4-3-3 · batti punizioni e angoli da sinistra'),
          findsOneWidget,
        );
        expect(find.text('Pubblicata oggi'), findsOneWidget);
        expect(find.text('TU'), findsOneWidget);
        expect(
          find.bySemanticsLabel('CDC: Demo Direttivo, sei tu'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('ATT: Marco Rossi'), findsOneWidget);

        await tester.tap(find.text('9 Rossi'));
        await tester.pumpAndSettle();
        expect(find.text('CARTA GIOCATORE'), findsOneWidget);
        expect(find.textContaining('MARCO ROSSI'), findsWidgets);
      },
    );

    testWidgets('chi non gioca lo legge in cima e apre la carta anche dai nomi '
        'in panchina', (tester) async {
      final server = await publishedAt(
        monday(18),
        change: (f) => f.assign(6, null).assign(0, null),
      );
      await startAppAt(
        tester,
        monday(20),
        overrides: [formationRepositoryProvider.overrideWithValue(server)],
      );
      await goToSection(tester, 'Formazione');
      expect(strip('Stasera non sei tra i titolari'), findsOneWidget);
      expect(find.text('TU'), findsNothing);
      await scrollAndTap(tester, find.textContaining('Andrea Neri'));
      expect(find.text('CARTA GIOCATORE'), findsOneWidget);
    });

    testWidgets('una formazione vecchia non sembra quella di stasera', (
      tester,
    ) async {
      final server = await publishedAt(italyAt(2026, 12, 18, 20));
      await startAppAt(
        tester,
        monday(17),
        overrides: [formationRepositoryProvider.overrideWithValue(server)],
      );
      await goToSection(tester, 'Formazione');
      expect(strip('Quella di stasera non è ancora uscita'), findsOneWidget);
      expect(find.text('ULTIMA: 18 DICEMBRE · 4-3-3'), findsOneWidget);
      expect(find.textContaining('SEI TITOLARE'), findsNothing);
      expect(find.text('TU'), findsNothing);
      // Niente verde né modulo accanto alla prossima partita, niente panchina.
      expect(find.textContaining('Pubblicata'), findsNothing);
      expect(find.text('4-3-3'), findsNothing);
      await tester.scrollUntilVisible(find.text('Condividi PDF'), 200);
      expect(find.text('PANCHINA'), findsNothing);
      expect(find.text('PALLE INATTIVE'), findsNothing);
      // Il Direttivo la prepara da qui: è una bozza, non "Ripubblica".
      await tester.scrollUntilVisible(find.text('Prepara la formazione'), -200);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prepara la formazione'));
      await tester.pumpAndSettle();
      expect(find.text('Ultima: 18 dicembre'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Pubblica la formazione di stasera'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Ripubblica e avvisa i giocatori'), findsNothing);
    });

    testWidgets('con il club in pausa non si aspetta nessuna formazione', (
      tester,
    ) async {
      final server = await publishedAt(italyAt(2026, 12, 18, 20));
      await startAppAt(
        tester,
        monday(17),
        overrides: [
          formationRepositoryProvider.overrideWithValue(server),
          breaksRepositoryProvider.overrideWithValue(
            DemoBreaksRepository([
              ClubBreak(startsOn: today, endsOn: today, reason: 'Natale'),
            ]),
          ),
        ],
      );
      await goToSection(tester, 'Formazione');
      expect(strip('Stasera non si gioca'), findsOneWidget);
      expect(find.text('Club in pausa: Natale.'), findsOneWidget);
      expect(find.textContaining('NON È ANCORA USCITA'), findsNothing);
      expect(find.text('ULTIMA: 18 DICEMBRE · 4-3-3'), findsOneWidget);
    });

    testWidgets(
      'ogni squadra ha la sua serata: di sabato gioca solo il Futuro',
      (tester) async {
        final saturday = italyAt(2026, 12, 26, 17);
        final events = DemoEventsRepository(now: saturday);
        await events.save(
          ClubEvent(
            id: '',
            type: EventType.torneo,
            team: Team.futuro,
            title: 'Coppa Riserve vs Aurora',
            startsAt: DateTime.utc(2026, 12, 26, 21, 30),
          ),
        );
        final server = await publishedAt(
          italyAt(2026, 12, 18, 20),
          teams: {Team.milanac, Team.futuro},
        );
        await startAppAt(
          tester,
          saturday,
          overrides: [
            formationRepositoryProvider.overrideWithValue(server),
            eventsRepositoryProvider.overrideWithValue(events),
          ],
        );
        await goToSection(tester, 'Formazione');
        expect(strip('Stasera non si gioca'), findsOneWidget);
        expect(
          find.text('Nessuna partita di MILANAC in calendario.'),
          findsOneWidget,
        );
        await tester.tap(find.text('FUTURO'));
        await tester.pumpAndSettle();
        expect(strip('Quella di stasera non è ancora uscita'), findsOneWidget);
      },
    );
  });

  group('Home', () {
    testWidgets('"sei titolare" appena la formazione di stasera esce, anche da '
        'un altro telefono', (tester) async {
      final server = DemoFormationRepository(clock: () => monday(20));
      final chat = DemoChatRepository(clock: () => monday(20));
      await startAppAt(
        tester,
        monday(20),
        overrides: [
          formationRepositoryProvider.overrideWithValue(server),
          chatRepositoryProvider.overrideWithValue(chat),
        ],
      );
      expect(find.byType(LineupStrip), findsNothing);

      await server.publish(await server.loadCurrent(Team.milanac));
      chat.receive(
        ChatMessage(
          id: 'formazione',
          channelId: 'c-comunicazioni',
          authorId: 'demo',
          isSystem: true,
          body: 'Formazione MILANAC (4-3-3): POR Neri',
          meta: const {'type': 'formation', 'team': 'milanac', 'id': 'demo'},
          createdAt: monday(20),
        ),
      );
      await tester.pumpAndSettle();
      expect(strip('Sei titolare · CDC'), findsOneWidget);

      await tester.tap(strip('Sei titolare · CDC'));
      await tester.pumpAndSettle();
      expect(find.text('FORMAZIONE'), findsOneWidget);
      expect(find.text('TU'), findsOneWidget);
    });

    testWidgets('niente striscia con quella di ieri, né per chi ha detto che '
        'non c\'è', (tester) async {
      final container = await startAppAt(
        tester,
        monday(20),
        overrides: [
          formationRepositoryProvider.overrideWithValue(
            await publishedAt(italyAt(2026, 12, 20, 20)),
          ),
        ],
      );
      expect(find.byType(LineupStrip), findsNothing);

      // Quella di stasera, senza di lui.
      final server = container.read(formationRepositoryProvider);
      final tonight = DemoFormationRepository(clock: () => monday(20));
      final f = (await server.loadCurrent(Team.milanac)).assign(6, null);
      await tester.pumpWidget(const SizedBox());
      final attendance = DemoAttendanceRepository(today: today);
      await tonight.publish(f);
      await startAppAt(
        tester,
        monday(20),
        overrides: [
          formationRepositoryProvider.overrideWithValue(tonight),
          attendanceRepositoryProvider.overrideWithValue(attendance),
        ],
      );
      expect(strip('Stasera non sei tra i titolari'), findsOneWidget);
      await attendance.save(answer('demo', AttendanceStatus.assente));
      await tester.pumpAndSettle();
      expect(find.byType(LineupStrip), findsNothing);
    });

    testWidgets('chi gioca in tutte e due le squadre: conta quella in cui è '
        'titolare, e si apre quella', (tester) async {
      final server = DemoFormationRepository(clock: () => monday(20));
      await server.publish(
        (await server.loadCurrent(Team.milanac)).assign(6, null),
      );
      await server.publish(
        (await server.loadCurrent(Team.futuro)).assign(9, 'demo'),
      );
      final container = await startAppAt(
        tester,
        monday(20),
        overrides: [formationRepositoryProvider.overrideWithValue(server)],
      );
      playIn(container, {Team.milanac, Team.futuro});
      await tester.pumpAndSettle();
      expect(find.byType(LineupStrip), findsOneWidget);
      expect(strip('Sei titolare · ATT'), findsOneWidget);
      expect(find.text('MILANAC FUTURO · Modulo 4-4-2'), findsOneWidget);
      await tester.tap(strip('Sei titolare · ATT'));
      await tester.pumpAndSettle();
      expect(container.read(formationTeamProvider(Team.futuro)), Team.futuro);
      expect(find.text('23 Verdi'), findsOneWidget);
    });
  });

  group('La bozza del Direttivo non si perde', () {
    Future<void> openEditor(WidgetTester tester) async {
      await goToSection(tester, 'Formazione');
      await tester.tap(find.text('Prepara la formazione'));
      await tester.pumpAndSettle();
      expect(find.text('FORMAZIONI'), findsOneWidget);
    }

    testWidgets('tornando sull\'app senza rete', (tester) async {
      final server = _FlakyFormations();
      await startAppAt(
        tester,
        monday(17),
        overrides: [formationRepositoryProvider.overrideWithValue(server)],
      );
      await openEditor(tester);
      // La modifica si salva, poi la rete cade: niente più letture.
      server.offline = true;
      await tester.tap(find.text('3-5-2'));
      await tester.pumpAndSettle();
      await leaveAndComeBack(tester);

      // Si vede ancora, e la modifica dopo parte da lì.
      await tester.tap(find.text('1 Neri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Libera la posizione'));
      await tester.pumpAndSettle();
      server.offline = false;
      final saved = await server.loadCurrent(Team.milanac);
      expect(saved.module, '3-5-2');
      expect(saved.players.containsValue('p4'), isFalse);
      // L'app riprova da sola a leggere: si aspetta che finisca.
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text('9 Rossi'), findsOneWidget);
    });

    testWidgets('guardando l\'altra squadra mentre si salva', (tester) async {
      final server = _FlakyFormations()..slow = true;
      await startAppAt(
        tester,
        monday(17),
        overrides: [formationRepositoryProvider.overrideWithValue(server)],
      );
      await openEditor(tester);
      bool chosen(String module) => tester
          .widget<FilterPill>(find.widgetWithText(FilterPill, module))
          .selected;
      await tester.tap(find.text('3-5-2'));
      await tester.pump();
      await tester.tap(find.text('FUTURO'));
      await tester.pump();
      await tester.pump();
      expect(chosen('4-4-2'), isTrue);
      await tester.tap(find.text('MILANAC'));
      await tester.pump();
      await tester.pump();
      expect(chosen('3-5-2'), isTrue, reason: 'non è ancora salvata');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(chosen('3-5-2'), isTrue);
      expect((await server.loadCurrent(Team.milanac)).module, '3-5-2');
    });

    testWidgets('se mentre si sceglie un giocatore arriva la modifica di un '
        'altro telefono, restano tutte e due', (tester) async {
      final container = await startAppAt(tester, monday(17));
      final server = container.read(formationRepositoryProvider);
      await openEditor(tester);
      await tester.tap(find.text('1 Neri'));
      await tester.pumpAndSettle();
      // Con il foglio aperto, un altro del Direttivo cambia modulo.
      await server.save(
        (await server.loadCurrent(Team.milanac)).copyWith(module: '4-4-2'),
      );
      container.invalidate(formationProvider);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Libera la posizione'));
      await tester.pumpAndSettle();
      final saved = await server.loadCurrent(Team.milanac);
      expect(saved.module, '4-4-2');
      expect(saved.players.containsValue('p4'), isFalse);
    });
  });
}
