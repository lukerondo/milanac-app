import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/auth_repository.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/italian_time.dart';
import 'package:milanac/core/local_flags.dart';
import 'package:milanac/core/push/browser_notifications.dart';
import 'package:milanac/core/push/local_reminders.dart';
import 'package:milanac/core/push/push_service.dart';
import 'package:milanac/core/push/web_push.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/auth/delete_account.dart';
import 'package:milanac/features/auth/entry_alerts.dart';
import 'package:milanac/features/auth/entry_request.dart';
import 'package:milanac/features/auth/login_page.dart';
import 'package:milanac/features/auth/pending_page.dart';
import 'package:milanac/features/carta/fut_card.dart';
import 'package:milanac/features/registrazione/registration_page.dart';
import 'package:milanac/main.dart';

import 'helpers.dart';

const _attesa = Profile(
  id: 'n1',
  displayName: 'NUOVO',
  role: ClubRole.pending,
  registrationCompleted: true,
  rulesAcceptedVersion: 1,
  entryRequested: true,
  fieldPosition: 'DC',
  overall: 74,
);

const _dentro = Profile(
  id: 'n1',
  displayName: 'NUOVO',
  role: ClubRole.giocatore,
  registrationCompleted: true,
  rulesAcceptedVersion: 1,
);

/// Il server finto dell'accesso: l'account di chi aspetta c'è ancora, oppure no.
class _FakeAuth extends DemoAuthRepository {
  bool exists = true;
  bool online = true;
  var signedOut = 0;
  FutureOr<void> Function()? onSignOut;
  final asked = <String>[];

  @override
  Future<bool> accountExists(String userId) async {
    asked.add(userId);
    if (!online) throw Exception('SocketException: rete assente');
    return exists;
  }

  @override
  Future<void> signOut() async {
    signedOut++;
    await onSignOut?.call();
  }
}

/// Un browser che non ha ancora risposto alla domanda delle notifiche.
class _FakeBrowser implements WebPushClient {
  @override
  WebPushPermission permission = WebPushPermission.ask;

  @override
  Future<WebPushSubscription> enable(String publicKey) async {
    permission = WebPushPermission.granted;
    return const WebPushSubscription(endpoint: 'E', p256dh: 'P', auth: 'A');
  }

  @override
  Future<WebPushSubscription?> current() async => null;
  @override
  Future<String?> disable() async => null;
  @override
  Stream<WebPushMessage> get messages => const Stream.empty();
}

class _FakeServer implements WebPushRepository {
  _FakeServer(this.key);
  final String? key;
  final rows = <String>[];

  @override
  Future<String?> publicKey() async => key;
  @override
  Future<void> register(WebPushSubscription s) async => rows.add(s.endpoint);
  @override
  Future<void> remove(String endpoint) async => rows.remove(endpoint);
}

/// Un telefono: il permesso si dà dal pulsante.
class _FakePhone extends EntryReminder {
  _FakePhone({required this.answer});
  final bool answer;

  @override
  Future<bool?> build() async => false;
  @override
  Future<bool> turnOn() async {
    state = AsyncData(answer);
    return answer;
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  late _FakeAuth auth;
  late MemoryFlags flags;
  setUp(() {
    auth = _FakeAuth();
    flags = MemoryFlags();
  });

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    Stream<Profile?>? profile,
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileProvider.overrideWith(
            (ref) => profile ?? Stream.value(_attesa),
          ),
          authRepositoryProvider.overrideWithValue(auth),
          localFlagsProvider.overrideWithValue(flags),
          ...overrides,
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          scaffoldMessengerKey: messengerKey,
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> resume(WidgetTester tester) async {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
  }

  group('mentre si aspetta', () {
    testWidgets('si vede la propria carta e che cosa manca per entrare', (
      tester,
    ) async {
      await open(tester, const PendingPage());
      expect(find.byType(FutCard), findsOneWidget);
      expect(find.text('Profilo fatto'), findsOneWidget);
      expect(find.text('Regolamento accettato'), findsOneWidget);
      expect(find.text('Il Direttivo ti accetta'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('In attesa')), findsOneWidget);
      expect(find.textContaining('Richiesta inviata'), findsOneWidget);
      // Qui nessun avviso arriverebbe: il pulsante non c'è.
      expect(find.text('Avvisami quando mi accettano'), findsNothing);
      expect(find.text('Ricordamelo domani'), findsNothing);
    });

    testWidgets('nel browser "Avvisami" chiede il permesso solo al tocco', (
      tester,
    ) async {
      final browser = _FakeBrowser();
      final server = _FakeServer('CHIAVE');
      await open(
        tester,
        const PendingPage(),
        overrides: [
          webPushClientProvider.overrideWithValue(browser),
          webPushRepositoryProvider.overrideWithValue(server),
        ],
      );
      // La chiave si è letta senza proporre niente: c'è già il pulsante.
      expect(find.text(BrowserNotifications.proposal), findsNothing);
      expect(browser.permission, WebPushPermission.ask);

      await tester.tap(find.text('Avvisami quando mi accettano'));
      await tester.pumpAndSettle();
      expect(server.rows, ['E']);
      expect(find.text('Avvisami quando mi accettano'), findsNothing);
      expect(find.textContaining('ti arriva una notifica'), findsOneWidget);
    });

    testWidgets('server senza le chiavi: niente pulsante che non funziona', (
      tester,
    ) async {
      await open(
        tester,
        const PendingPage(),
        overrides: [
          webPushClientProvider.overrideWithValue(_FakeBrowser()),
          webPushRepositoryProvider.overrideWithValue(_FakeServer(null)),
        ],
      );
      expect(find.text('Avvisami quando mi accettano'), findsNothing);
    });

    for (final (answer, expected) in [
      (true, 'Domani alle 19 il telefono ti ricorda di guardare.'),
      (false, 'si accendono dalle impostazioni del telefono'),
    ]) {
      testWidgets(
        'sul telefono "Ricordamelo domani", permesso ${answer ? 'dato' : 'negato'}',
        (tester) async {
          await open(
            tester,
            const PendingPage(),
            overrides: [
              entryReminderProvider.overrideWith(
                () => _FakePhone(answer: answer),
              ),
            ],
          );
          expect(find.textContaining(expected), findsNothing);
          await tester.tap(find.text('Ricordamelo domani'));
          await tester.pumpAndSettle();
          expect(find.textContaining(expected), findsOneWidget);
        },
      );
    }

    test('il promemoria del telefono: domani alle 19, ora italiana', () {
      List<LocalReminder> plan(DateTime clock, Profile profile) =>
          plannedReminders(
            now: fromItalianClock(clock),
            profile: profile,
            events: const [],
            breaks: const [],
            attendance: const [],
            matches: const [],
          );
      // L'ultimo dell'anno, a pochi minuti dalla mezzanotte italiana.
      final reminder = plan(DateTime.utc(2026, 12, 31, 23, 50), _attesa).single;
      expect(reminder.at, DateTime.utc(2027, 1, 1, 19));
      expect(reminder.route, '/');
      // Una volta dentro sparisce: restano quelli delle presenze.
      final after = plan(DateTime.utc(2027, 1, 4, 9), _dentro);
      expect(after, isNotEmpty);
      expect(after.map((r) => r.id), isNot(contains(reminder.id)));
    });
  });

  group('richiesta rifiutata', () {
    testWidgets('con la pagina aperta: si legge al ritorno nell\'app, poi si '
        'esce', (tester) async {
      await open(tester, const PendingPage());
      expect(find.text(entryRefusedTitle), findsNothing);

      auth.exists = false;
      await resume(tester);
      expect(find.text(entryRefusedTitle), findsOneWidget);
      expect(find.textContaining('Richiesta inviata'), findsNothing);
      expect(auth.asked.toSet(), {'n1'});

      await tester.tap(find.text('Esci'));
      await tester.pumpAndSettle();
      expect(auth.signedOut, 1);
      expect(await flags.getString(EntryRequest.key), isEmpty);
    });

    testWidgets('con la pagina aperta se ne accorge anche da sola', (
      tester,
    ) async {
      await open(tester, const PendingPage());
      auth.exists = false;
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(find.text(entryRefusedTitle), findsOneWidget);
    });

    testWidgets('senza rete non si dà una brutta notizia', (tester) async {
      await open(tester, const PendingPage());
      auth
        ..exists = false
        ..online = false;
      await resume(tester);
      expect(find.text(entryRefusedTitle), findsNothing);
      expect(find.textContaining('Richiesta inviata'), findsOneWidget);
    });

    for (final (exists, expected) in [
      (false, entryRefusedTitle),
      (true, 'Profilo non trovato: riprova, oppure esci e rientra.'),
    ]) {
      testWidgets(
        'profilo sparito, account ${exists ? 'che c\'è' : 'eliminato'}: '
        'si legge il perché',
        (tester) async {
          await flags.setString(EntryRequest.key, 'n1');
          auth.exists = exists;
          await open(
            tester,
            const RegistrationPage(),
            profile: Stream.value(null),
            overrides: [hasAccountProvider.overrideWithValue(true)],
          );
          expect(find.text(expected), findsOneWidget);
          expect(find.byType(EntryRefused), findsNWidgets(exists ? 0 : 1));
        },
      );
    }

    testWidgets('app riaperta il giorno dopo: lo dice la pagina di accesso, '
        'finché non si chiude', (tester) async {
      await flags.setString(EntryRequest.key, 'n1');
      auth.exists = false;
      await open(tester, const LoginPage(), profile: Stream.value(null));
      expect(find.text(entryRefusedTitle), findsOneWidget);
      expect(find.text('Password dimenticata?'), findsOneWidget);

      await tester.tap(find.byTooltip('Chiudi'));
      await tester.pumpAndSettle();
      expect(find.text(entryRefusedTitle), findsNothing);
      expect(await flags.getString(EntryRequest.key), isEmpty);
    });

    testWidgets('chi non ha mai chiesto di entrare non fa nessuna domanda al '
        'server', (tester) async {
      auth.exists = false;
      await open(tester, const LoginPage(), profile: Stream.value(null));
      expect(find.text(entryRefusedTitle), findsNothing);
      expect(auth.asked, isEmpty);
    });

    testWidgets(
      'uscendo la richiesta è chiusa, anche se il profilo si ricarica '
      'con quello di prima',
      (tester) async {
        var inside = true;
        await open(
          tester,
          const PendingPage(),
          profile: Stream.multi((c) => c.add(inside ? _attesa : null)),
        );
        expect(await flags.getString(EntryRequest.key), 'n1');
        final container = ProviderScope.containerOf(
          tester.element(find.byType(PendingPage)),
        );
        auth.onSignOut = () {
          inside = false;
          container.invalidate(profileProvider);
        };
        await scrollAndTap(tester, find.text('Esci'));
        expect(auth.signedOut, 1);
        expect(await flags.getString(EntryRequest.key), isEmpty);
      },
    );

    testWidgets(
      '"Esci" dopo il rifiuto: l\'accesso non lo ripete, nemmeno mentre '
      'aspetta la rete',
      (tester) async {
        final inside = ValueNotifier(true);
        addTearDown(inside.dispose);
        await open(
          tester,
          ValueListenableBuilder(
            valueListenable: inside,
            builder: (_, inside, _) =>
                inside ? const PendingPage() : const LoginPage(),
          ),
        );
        auth.exists = false;
        await resume(tester);
        expect(find.byType(EntryRefused), findsOneWidget);
        // La sessione si chiude subito, la risposta del server arriva dopo.
        auth.onSignOut = () {
          inside.value = false;
          return Future<void>.delayed(const Duration(seconds: 3));
        };
        await tester.tap(find.text('Esci'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(LoginPage), findsOneWidget);
        expect(find.text(entryRefusedTitle), findsNothing);
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets('accettato: la richiesta non è più in sospeso, anche se '
        'l\'account si elimina dopo', (tester) async {
      await flags.setString(EntryRequest.key, 'n1');
      final container = ProviderContainer(
        overrides: [
          profileProvider.overrideWith((ref) => Stream.value(_dentro)),
          localFlagsProvider.overrideWithValue(flags),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MilanacApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(await flags.getString(EntryRequest.key), isEmpty);
    });

    test('con l\'email del club si sa a chi scrivere', () {
      expect(entryRefusedText(''), contains('qualcuno del Direttivo'));
      expect(entryRefusedText('club@example.com'), contains('club@example'));
    });
  });
}
