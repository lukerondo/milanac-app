import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/notify_prefs.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/errors.dart';
import 'package:milanac/core/italian_time.dart';
import 'package:milanac/core/push/alerts.dart';
import 'package:milanac/core/push/lobby_call.dart';
import 'package:milanac/core/push/push_service.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/features/calendario/club_event.dart';
import 'package:milanac/features/calendario/events_repository.dart';
import 'package:milanac/features/chat/chat_repository.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/presenze/attendance_repository.dart';

import 'home_test.dart' show startAppAt, todayInItalyAt;

/// La partita di oggi alle 21:30 italiane (id restituito).
Future<String> _matchToday(ProviderContainer container, DateTime now) async {
  final today = italianClock(now);
  final repo = container.read(eventsRepositoryProvider);
  await repo.save(
    ClubEvent(
      id: '',
      type: EventType.torneo,
      title: 'FVPA Serie B – 4ª giornata vs Lupi Grigi',
      startsAt: DateTime.utc(today.year, today.month, today.day, 21, 30),
    ),
  );
  final events = await repo.watchAll().first;
  return events.firstWhere((e) => e.title.contains('Lupi Grigi')).id;
}

const _giocatore = Profile(
  id: 'demo',
  displayName: 'Demo Giocatore',
  role: ClubRole.giocatore,
  registrationCompleted: true,
  notifyPrefs: NotifyPrefs({NotifyCategory.partite}),
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('Chiamata in lobby (demo come il server): solo le partite, nelle ore '
      'della partita, una ogni 3 minuti', () async {
    var now = todayInItalyAt(19, 0);
    final repo = DemoEventsRepository(clock: () => now);
    final today = italianClock(now);
    await repo.save(
      ClubEvent(
        id: '',
        type: EventType.amichevole,
        title: 'Amichevole vs Orsi',
        startsAt: DateTime.utc(today.year, today.month, today.day, 21, 30),
      ),
    );
    await repo.save(
      ClubEvent(
        id: '',
        type: EventType.allenamento,
        title: 'Allenamento',
        startsAt: DateTime.utc(today.year, today.month, today.day, 21, 30),
      ),
    );
    final events = await repo.watchAll().first;
    final match = events.firstWhere((e) => e.title == 'Amichevole vs Orsi').id;
    final training = events.firstWhere((e) => e.title == 'Allenamento').id;

    Future<String> refused(String id) async {
      try {
        await repo.callToLobby(id);
      } on AppError catch (e) {
        return e.message;
      }
      fail('doveva rifiutare');
    }

    // Alle 19:00 mancano due ore e mezza.
    expect(await refused(match), contains('nelle ore della partita'));
    expect(await refused(training), 'Partita non trovata.');
    now = todayInItalyAt(21, 0);
    expect(await repo.callToLobby(match), now);
    now = now.add(const Duration(minutes: 2));
    expect(await refused(match), contains('chiamata da poco'));
    now = now.add(const Duration(minutes: 1));
    expect(await repo.callToLobby(match), now);
    expect(repo.lobbyCalls[match], hasLength(2));
    // Due ore dopo l'inizio non si chiama più.
    now = todayInItalyAt(23, 31);
    expect(await refused(match), contains('nelle ore della partita'));
  });

  testWidgets('Match Day del Direttivo: quando arrivano i promemoria (in party '
      '30 minuti prima, in lobby 10 minuti prima), poi "Chiama" la squadra in '
      'lobby (non due volte di fila)', (tester) async {
    var now = todayInItalyAt(18, 54);
    final container = await startAppAt(tester, now, clock: () => now);
    await _matchToday(container, now);
    await tester.pumpAndSettle();

    expect(
      find.text('In party alle 21:00, in lobby alle 21:20'),
      findsOneWidget,
    );
    // Prima delle 19:30 non si chiama ancora nessuno.
    expect(find.text('Chiama'), findsNothing);

    // Trenta minuti prima: tutti in party (regolamento), poi la lobby.
    now = todayInItalyAt(21, 5);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Tutti in party! In lobby alle 21:20'), findsOneWidget);
    await tester.ensureVisible(find.text('Chiama'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chiama'));
    await tester.pumpAndSettle();
    expect(find.text('Chiamare la squadra in lobby?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Chiama'));
    await tester.pumpAndSettle();
    expect(find.text('Squadra chiamata in lobby.'), findsOneWidget);
    final repo =
        container.read(eventsRepositoryProvider) as DemoEventsRepository;
    expect(repo.lobbyCalls.values.single, hasLength(1));
    // Chi ha l'app chiusa si raggiunge dal gruppo, con il messaggio già pronto.
    final shared = <String>[];
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(share, (call) async {
      shared.add((call.arguments as Map)['text'] as String);
      return 'dev.fluttercommunity.plus/share/success';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(share, null));
    await tester.tap(find.text('Manda nel gruppo'));
    await tester.pumpAndSettle();
    expect(shared.single, startsWith('Tutti in lobby!\nContro '));
    expect(shared.single, contains(', ore 21:30.'));

    // Subito dopo: la chiamata non riparte.
    expect(find.text('Manda nel gruppo'), findsNothing);
    await tester.tap(find.text('Chiama'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Chiama'));
    await tester.pumpAndSettle();
    expect(find.textContaining('chiamata da poco'), findsOneWidget);
    expect(repo.lobbyCalls.values.single, hasLength(1));

    // Dieci minuti prima: lobby aperta. A partita iniziata il Direttivo può ancora
    // chiamare chi manca.
    now = todayInItalyAt(21, 22);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Lobby aperta: si entra!'), findsOneWidget);
    now = todayInItalyAt(21, 40);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    // Con il tabellone più basso ("IN CORSO") la Home è scorsa oltre la card: si risale.
    await tester.scrollUntilVisible(
      find.text('Manca qualcuno? Chiamalo in lobby'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Manca qualcuno? Chiamalo in lobby'), findsOneWidget);
    expect(find.text('Chiama'), findsOneWidget);
  });

  testWidgets('dove qualcosa suona davvero il Match Day parla di promemoria', (
    tester,
  ) async {
    final now = todayInItalyAt(18, 54);
    final container = await startAppAt(
      tester,
      now,
      overrides: [alertsProvider.overrideWithValue(Alerts.phone)],
    );
    await _matchToday(container, now);
    await tester.pumpAndSettle();
    expect(
      find.text('Promemoria: in party alle 21:00, in lobby alle 21:20'),
      findsOneWidget,
    );
  });

  testWidgets(
    'la chiamata scritta in chat avvisa con l\'app aperta, ma non due volte '
    'dove arriva anche la notifica del server',
    (tester) async {
      addTearDown(() => messengerKey.currentState?.clearSnackBars());
      for (final (alerts, seen) in [
        (Alerts.none, findsOneWidget),
        (Alerts.phone, findsOneWidget),
        (Alerts.server, findsNothing),
      ]) {
        final chat = DemoChatRepository();
        await startAppAt(
          tester,
          todayInItalyAt(21, 5),
          overrides: [
            alertsProvider.overrideWithValue(alerts),
            chatRepositoryProvider.overrideWithValue(chat),
          ],
        );
        chat.receive(
          ChatMessage(
            id: 'chiamata-${alerts.name}',
            channelId: 'c-main',
            authorId: 'p2',
            isSystem: true,
            body: 'Tutti in lobby! Coppa vs Lupi, ore 21:30 (${alerts.name})',
            meta: const {'type': 'lobby_call'},
            createdAt: DateTime.now(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), seen, reason: alerts.name);
        messengerKey.currentState!.clearSnackBars();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
  );

  test('il messaggio per il gruppo: avversario, ora e codice del party', () {
    ClubEvent match(String title, {String? code}) => ClubEvent(
      id: 'e1',
      type: EventType.torneo,
      title: title,
      startsAt: DateTime.utc(2027, 1, 4, 21, 30),
      team: Team.milanac,
      partyCode: code,
    );
    expect(
      lobbyCallText(match('FVPA – 3ª giornata vs Lupi', code: 'MILANAC21')),
      'Tutti in lobby!\nContro Lupi, ore 21:30.\nParty: MILANAC21',
    );
    expect(
      lobbyCallText(match('Finale di coppa')),
      'Tutti in lobby!\nFinale di coppa, ore 21:30.',
    );
  });

  testWidgets('Giocatore con i promemoria spenti: lo dice e porta alle '
      'impostazioni, dove c\'è "Promemoria partita"; niente "Chiama"', (
    tester,
  ) async {
    final now = todayInItalyAt(18, 54);
    final container = await startAppAt(
      tester,
      now,
      overrides: [
        profileProvider.overrideWith((ref) => Stream.value(_giocatore)),
      ],
    );
    await _matchToday(container, now);
    await tester.pumpAndSettle();

    expect(find.text('Promemoria partita spenti'), findsOneWidget);
    expect(find.text('Chiama'), findsNothing);
    await tester.ensureVisible(find.text('Promemoria partita spenti'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Promemoria partita spenti'));
    await tester.pumpAndSettle();
    final toggle = find.widgetWithText(SwitchListTile, 'Promemoria partita');
    expect(toggle, findsOneWidget);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });

  testWidgets(
    'Direttivo: spegne i promemoria nelle impostazioni e il Match Day '
    'lo mostra',
    (tester) async {
      final now = todayInItalyAt(18, 54);
      final container = await startAppAt(tester, now);
      await _matchToday(container, now);
      await tester.pumpAndSettle();
      container
          .read(demoProfileProvider.notifier)
          .update(
            (p) => p.withNotifyPrefs(
              p.notifyPrefs.set(NotifyCategory.partite, false),
            ),
          );
      await tester.pumpAndSettle();
      expect(find.text('Promemoria partita spenti'), findsOneWidget);
      container
          .read(demoProfileProvider.notifier)
          .update(
            (p) => p.withNotifyPrefs(
              p.notifyPrefs.set(NotifyCategory.partite, true),
            ),
          );
      await tester.pumpAndSettle();
      expect(
        find.text('In party alle 21:00, in lobby alle 21:20'),
        findsOneWidget,
      );
      expect(
        const NotifyPrefs({NotifyCategory.partite}).toJson()['partite'],
        isFalse,
      );
    },
  );

  testWidgets(
    'Chi è assente non riceve i promemoria e il Match Day lo dice; il '
    'Direttivo assente può comunque chiamare la squadra',
    (tester) async {
      var now = todayInItalyAt(17, 30);
      final container = await startAppAt(
        tester,
        now,
        clock: () => now,
        overrides: [
          profileProvider.overrideWith(
            (ref) => Stream.value(
              const Profile(
                id: 'demo',
                displayName: 'Demo Giocatore',
                role: ClubRole.giocatore,
                registrationCompleted: true,
              ),
            ),
          ),
        ],
      );
      await _matchToday(container, now);
      await container
          .read(attendanceRepositoryProvider)
          .save(
            AttendanceEntry(
              playerId: 'demo',
              date: italianDay(now),
              status: AttendanceStatus.assente,
            ),
          );
      await tester.pumpAndSettle();
      expect(find.text('Sei assente: niente promemoria'), findsOneWidget);
      expect(
        find.text('In party alle 21:00, in lobby alle 21:20'),
        findsNothing,
      );
      expect(find.text('Chiama'), findsNothing);
    },
  );

  testWidgets(
    'Direttivo assente: niente promemoria per sé, ma "Chiama" resta',
    (tester) async {
      final now = todayInItalyAt(20, 45);
      final container = await startAppAt(tester, now);
      await _matchToday(container, now);
      await container
          .read(attendanceRepositoryProvider)
          .save(
            AttendanceEntry(
              playerId: 'demo',
              date: italianDay(now),
              status: AttendanceStatus.assente,
            ),
          );
      await tester.pumpAndSettle();
      expect(find.text('Chiama la squadra in lobby'), findsOneWidget);
      expect(find.text('Chiama'), findsOneWidget);
    },
  );

  test('La funzione notify gestisce ogni promemoria che il database manda, '
      'anche "ora" di prima della migrazione 0034', () {
    // I workflow Database e Funzioni partono ognuno per conto suo: se la funzione nuova
    // arriva prima della 0034, il database manda ancora "ora" (un'ora prima) e la notifica
    // non deve andare persa. Il ramo "ora" (e questo controllo) si toglie quando la 0034 è
    // in produzione.
    final sent = {
      for (final f in Directory(
        'supabase/migrations',
      ).listSync().whereType<File>())
        for (final m in RegExp(
          r"'kind', 'match_reminder',[^)]*'when', '(\w+)'",
        ).allMatches(f.readAsStringSync()))
          m.group(1)!,
    };
    expect(sent, {'ora', 'party', 'lobby', 'chiamata'});
    final notify = File('supabase/functions/notify/index.ts')
        .readAsStringSync();
    final handled = {
      for (final m in RegExp(r'when === "(\w+)"').allMatches(notify))
        m.group(1)!,
    };
    expect(handled, containsAll(sent));
    // Con il titolo di prima: "Tra un'ora si gioca".
    expect(
      RegExp(
        r'''when === "ora"\s*\?\s*\(minutes >= 50 \? "⚽ Tra un'ora si gioca"''',
      ).hasMatch(notify),
      isTrue,
    );
  });
}
