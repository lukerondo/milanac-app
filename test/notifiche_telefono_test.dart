import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/clock.dart';
import 'package:milanac/core/italian_time.dart';
import 'package:milanac/core/local_flags.dart';
import 'package:milanac/core/push/alerts.dart';
import 'package:milanac/core/push/local_reminders.dart';
import 'package:milanac/core/push/phone_notifications.dart';
import 'package:milanac/core/push/push_service.dart';
import 'package:milanac/core/push/reminders_invite.dart';
import 'package:milanac/core/router.dart';
import 'package:milanac/features/intro/intro_state.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/presenze/attendance_repository.dart';
import 'package:milanac/main.dart';

/// Il sistema delle notifiche di un telefono finto.
class _FakePhone implements ReminderScheduler {
  _FakePhone({this.on = false});

  /// Le notifiche di MILANAC sono accese nel telefono.
  bool on;

  /// Cosa risponde l'utente alla domanda del sistema.
  bool answer = true;

  /// L'avvio non riesce le prime volte.
  int initFailures = 0;
  int asked = 0;
  int settingsOpened = 0;
  final scheduled = <int, LocalReminder>{};

  @override
  Future<void> init(void Function(String route) onOpen) async {
    if (initFailures > 0) {
      initFailures--;
      throw Exception('il telefono non risponde');
    }
  }

  @override
  Future<bool> enabled() async => on;

  @override
  Future<bool> requestPermission() async {
    asked++;
    return on = answer;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<Set<int>> pendingIds() async => scheduled.keys.toSet();

  @override
  Future<void> cancel(int id) async => scheduled.remove(id);

  @override
  Future<void> schedule(LocalReminder r) async => scheduled[r.id] = r;
}

/// Giovedì 7 gennaio 2027, ore 12 italiane.
final _giovedi = fromItalianClock(DateTime.utc(2027, 1, 7, 12));

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  /// L'app su un telefono: la demo con i promemoria accesi.
  Future<ProviderContainer> startApp(
    WidgetTester tester,
    _FakePhone phone, {
    DateTime Function()? clock,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        localRemindersSupportedProvider.overrideWithValue(true),
        localRemindersServiceProvider.overrideWithValue(LocalReminders(phone)),
        clockProvider.overrideWithValue(clock ?? () => _giovedi),
      ],
    );
    addTearDown(container.dispose);
    container.read(introDoneProvider.notifier).complete();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MilanacApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  /// Una risposta alle presenze di [day] gennaio salvata dall'app.
  Future<void> answer(
    ProviderContainer container,
    WidgetTester tester, {
    int day = 7,
    String playerId = 'demo',
    AttendanceStatus status = AttendanceStatus.presente,
  }) async {
    await container
        .read(attendanceRepositoryProvider)
        .save(
          AttendanceEntry(
            playerId: playerId,
            date: DateTime(2027, 1, day),
            status: status,
          ),
        );
    await tester.pump();
    await tester.pump(inviteDelay);
    await tester.pumpAndSettle();
  }

  final invite = find.text('TI AVVISIAMO PRIMA DELLE 18:30');

  testWidgets('il permesso si propone dopo la prima risposta, non all\'avvio; dal sì i '
      'promemoria sono programmati', (tester) async {
    final phone = _FakePhone();
    final container = await startApp(tester, phone);
    await tester.pump(const Duration(seconds: 5));
    expect(invite, findsNothing);
    expect(phone.asked, 0);
    expect(phone.scheduled, isEmpty);

    // Un elenco riletto e una serata passata non sono una risposta appena data.
    await answer(container, tester, day: 6);
    container.invalidate(attendanceProvider);
    await tester.pumpAndSettle();
    await tester.pump(inviteDelay);
    await tester.pumpAndSettle();
    expect(invite, findsNothing);

    // La risposta di un altro (la scrive il Direttivo) non c'entra.
    await answer(container, tester, playerId: 'p3');
    expect(invite, findsNothing);

    await answer(container, tester);
    expect(invite, findsOneWidget);
    expect(phone.asked, 0, reason: 'prima si spiega, poi si chiede');
    await tester.tap(find.text('Attiva i promemoria'));
    await tester.pumpAndSettle();
    expect(phone.asked, 1);
    expect(invite, findsNothing);
    expect(find.text(PhoneNotifications.onMessage), findsOneWidget);
    expect(
      container.read(phoneNotificationsProvider),
      PhoneNotificationStatus.on,
    );
    expect(
      phone.scheduled.values.where((r) => r.route == '/presenze'),
      isNotEmpty,
    );
    // Stasera ha risposto: niente promemoria per stasera.
    expect(
      phone.scheduled.values.where(
        (r) => r.route == '/presenze' && r.at.day == 7,
      ),
      isEmpty,
    );

    // Non si propone più.
    await answer(container, tester, status: AttendanceStatus.assente);
    expect(invite, findsNothing);
  });

  testWidgets('"Non ora": si ripropone una volta sola, dopo una settimana', (
    tester,
  ) async {
    var now = _giovedi;
    final phone = _FakePhone();
    final container = await startApp(tester, phone, clock: () => now);
    await answer(container, tester);
    await tester.tap(find.text('Non ora'));
    await tester.pumpAndSettle();
    expect(invite, findsNothing);
    expect(phone.asked, 0);

    now = now.add(const Duration(days: 6));
    await answer(container, tester, day: 13);
    expect(invite, findsNothing, reason: 'troppo presto');

    now = now.add(const Duration(days: 1));
    await answer(container, tester, day: 14);
    expect(invite, findsOneWidget);
    // Chiuso con Indietro vale "Non ora": è la seconda volta, basta così.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    now = now.add(const Duration(days: 60));
    await answer(container, tester, day: 15);
    expect(invite, findsNothing);
    expect(phone.asked, 0);
  });

  testWidgets('il foglio non si apre sopra un altro', (tester) async {
    final phone = _FakePhone();
    final container = await startApp(tester, phone);
    final context = tester.element(find.byType(Scaffold).first);
    showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(title: Text('Altro')),
    ).ignore();
    await tester.pumpAndSettle();
    await answer(container, tester);
    expect(invite, findsNothing);
    expect(find.text('Altro'), findsOneWidget);
  });

  testWidgets('permesso negato: in Impostazioni si vede, e il pulsante apre le '
      'impostazioni del telefono; al ritorno i promemoria ripartono', (
    tester,
  ) async {
    final phone = _FakePhone()..answer = false;
    final container = await startApp(tester, phone);
    await answer(container, tester);
    await tester.tap(find.text('Attiva i promemoria'));
    await tester.pumpAndSettle();
    expect(find.text(PhoneNotifications.offMessage), findsOneWidget);
    expect(phone.scheduled, isEmpty);

    container.read(routerProvider).go('/impostazioni?sezione=notifiche');
    await tester.pumpAndSettle();
    expect(find.text('Promemoria spenti su questo telefono'), findsOneWidget);
    await tester.tap(find.text('Apri impostazioni'));
    await tester.pumpAndSettle();
    expect(phone.settingsOpened, 1);
    expect(phone.asked, 1, reason: 'il sistema non risponde due volte');

    // Accese nelle impostazioni del telefono, si torna nell'app.
    phone.on = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Promemoria spenti su questo telefono'), findsNothing);
    expect(phone.scheduled, isNotEmpty);
  });

  testWidgets('da Impostazioni si accendono anche senza aver visto il foglio', (
    tester,
  ) async {
    final phone = _FakePhone();
    final container = await startApp(tester, phone);
    container.read(routerProvider).go('/impostazioni?sezione=notifiche');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Attiva'));
    await tester.pumpAndSettle();
    expect(phone.asked, 1);
    expect(find.text('Promemoria spenti su questo telefono'), findsNothing);
    // I testi dicono quello che questo telefono fa davvero, senza le notifiche dal server.
    expect(
      find.text(
        'Se non hai ancora risposto: verso le 17:00 e le 17:30. Le risposte '
        'chiudono alle 18:30.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'questo telefono suona solo per i promemoria di presenze, partite e '
        'risultati.',
      ),
      findsOneWidget,
    );
  });

  test(
    'chi le aveva già accese non vede niente; spente dopo, si riaccendono dal '
    'telefono',
    () async {
      final phone = _FakePhone(on: true);
      final flags = MemoryFlags();
      final container = ProviderContainer(
        overrides: [
          localRemindersSupportedProvider.overrideWithValue(true),
          localRemindersServiceProvider.overrideWithValue(
            LocalReminders(phone),
          ),
          localFlagsProvider.overrideWithValue(flags),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(phoneNotificationsProvider, (_, _) {});
      final notifications = container.read(phoneNotificationsProvider.notifier);
      await notifications.refresh();
      expect(sub.read(), PhoneNotificationStatus.on);
      expect(await notifications.canPropose, isFalse);
      phone.on = false;
      await notifications.refresh();
      expect(sub.read(), PhoneNotificationStatus.off);
      expect(await notifications.canPropose, isFalse);
    },
  );

  test(
    'uscendo dall\'account si tolgono i promemoria di questo telefono',
    () async {
      final phone = _FakePhone(on: true);
      final account = StreamController<Profile?>();
      addTearDown(account.close);
      final container = ProviderContainer(
        overrides: [
          localRemindersSupportedProvider.overrideWithValue(true),
          localRemindersServiceProvider.overrideWithValue(
            LocalReminders(phone),
          ),
          clockProvider.overrideWithValue(() => _giovedi),
          profileProvider.overrideWith((ref) => account.stream),
        ],
      );
      addTearDown(container.dispose);
      container.listen(localRemindersProvider, (_, _) {});
      account.add(container.read(demoProfileProvider));
      await pumpEventQueue();
      expect(phone.scheduled, isNotEmpty);
      account.add(null);
      await pumpEventQueue();
      expect(phone.scheduled, isEmpty);
    },
  );

  test(
    'aprendo l\'app senza rete i promemoria già programmati restano',
    () async {
      final phone = _FakePhone(on: true);
      final sera = LocalReminder(
        id: 1,
        at: DateTime.utc(2027, 1, 7, 17),
        title: 'A',
        body: 'B',
        route: '/presenze',
      );
      phone.scheduled[sera.id] = sera;
      final account = StreamController<Profile?>();
      addTearDown(account.close);
      var known = false;
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          localRemindersSupportedProvider.overrideWithValue(true),
          localRemindersServiceProvider.overrideWithValue(
            LocalReminders(phone),
          ),
          clockProvider.overrideWithValue(() => _giovedi),
          accountKnownProvider.overrideWith((ref) => known),
          profileProvider.overrideWith((ref) => account.stream),
        ],
      );
      addTearDown(container.dispose);
      container.listen(localRemindersProvider, (_, _) {});
      // La sessione salvata non è ancora letta: il profilo dice già "nessuno".
      account.add(null);
      await pumpEventQueue();
      expect(phone.scheduled, isNotEmpty);
      // Poi si sa chi è entrato, ma il suo profilo senza rete non arriva.
      account.addError(Exception('niente rete'));
      await pumpEventQueue();
      known = true;
      container.invalidate(accountKnownProvider);
      await pumpEventQueue();
      expect(phone.scheduled, isNotEmpty);
      account.add(null);
      await pumpEventQueue();
      expect(phone.scheduled, isEmpty, reason: 'uscito dall\'account');
    },
  );

  test('un avvio fallito del sistema delle notifiche si riprova', () async {
    final phone = _FakePhone(on: true)..initFailures = 1;
    final reminders = LocalReminders(phone);
    final uno = [
      LocalReminder(
        id: 1,
        at: DateTime.utc(2027, 1, 7, 17),
        title: 'A',
        body: 'B',
        route: '/presenze',
      ),
    ];
    await reminders.sync(uno);
    expect(phone.scheduled, isEmpty);
    await reminders.sync(uno);
    expect(phone.scheduled.keys, [1]);
    // Quelli che non servono più si tolgono.
    await reminders.sync(const []);
    expect(phone.scheduled, isEmpty);
  });

  testWidgets('con le notifiche del server attive su questo telefono i suoi promemoria non '
      'servono', (tester) async {
    final active = PushService.instance.serverPushActive;
    addTearDown(() => active.value = false);
    final phone = _FakePhone(on: true);
    final container = await startApp(tester, phone);
    expect(phone.scheduled, isNotEmpty);
    expect(container.read(alertsProvider), Alerts.phone);
    active.value = true;
    await tester.pumpAndSettle();
    expect(container.read(alertsProvider), Alerts.server);
    expect(phone.scheduled, isEmpty, reason: 'suonerebbero due volte');
    active.value = false;
    await tester.pumpAndSettle();
    expect(phone.scheduled, isNotEmpty);
  });

  testWidgets(
    'l\'avviso con "Apri" se ne va da solo e non ferma i messaggi dopo',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(scaffoldMessengerKey: messengerKey, home: const Scaffold()),
      );
      PushService.instance.showInApp(
        title: '#Generale · Marco',
        body: 'Chi c\'è stasera?',
        data: const {'route': '/chat/main'},
      );
      showAppMessage('Risposta non salvata: riprova.');
      await tester.pumpAndSettle();
      expect(find.text('Apri'), findsOneWidget);
      expect(find.text('Risposta non salvata: riprova.'), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('Apri'), findsNothing);
      expect(find.text('Risposta non salvata: riprova.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  test('i testi di Impostazioni dicono quello che succede davvero', () {
    expect(
      attendanceReminderHint(Alerts.server),
      'Se non hai ancora risposto: alle 18:00 e alle 18:20. Le risposte chiudono '
      'alle 18:30.',
    );
    expect(
      attendanceReminderHint(Alerts.none),
      isNot(contains('18:00')),
      reason: 'dove non suona niente non si promette un orario',
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(
      attendanceReminderHint(Alerts.phone),
      contains('alle 17:45 e alle 18:10'),
    );
    expect(matchReminderHint(Alerts.phone), startsWith('Un\'ora prima'));
    expect(
      alwaysOnHint(Alerts.phone),
      endsWith('suona solo per i promemoria di presenze e partite.'),
    );
    expect(alwaysOnHint(Alerts.server), endsWith('non si possono spegnere.'));
    expect(
      alwaysOnHint(Alerts.none),
      endsWith('Qui li vedi quando apri l\'app.'),
    );
  });

  testWidgets(
    'il foglio si legge anche su uno schermo piccolo con il testo grande',
    (tester) async {
      tester.view.physicalSize = const Size(960, 1704); // 320 × 568
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: RemindersInvite())),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
