import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/push/push_service.dart';
import 'package:milanac/core/router.dart';
import 'package:milanac/features/intro/intro_state.dart';
import 'package:milanac/features/partite/partite_page.dart';
import 'package:milanac/features/presenze/presenze_page.dart';
import 'package:milanac/features/regolamento/rules_repository.dart';
import 'package:milanac/features/voce/voice_room_sheet.dart';
import 'package:milanac/main.dart';
import 'package:milanac/shared/editor_sheet.dart';

/// Indietro di Android sulle pagine che si aprono da sole (notifiche, link, promemoria):
/// si torna alla pagina da cui si arriva di solito, l'app non si chiude.
void main() {
  setUpAll(() => initializeDateFormatting('it'));

  Future<ProviderContainer> startApp(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: overrides);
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

  Future<void> go(ProviderContainer container, WidgetTester tester, String to) {
    container.read(routerProvider).go(to);
    return tester.pumpAndSettle();
  }

  /// Il tasto indietro: true se l'app l'ha gestito (cioè non si chiude).
  Future<bool> back(WidgetTester tester) async {
    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    return handled;
  }

  testWidgets(
    'Profilo aperto dalla notifica delle carte speciali: indietro porta '
    'alla Home',
    (tester) async {
      final container = await startApp(tester);
      await go(container, tester, '/carta');
      expect(find.text('IL TUO PROFILO'), findsOneWidget);
      expect(await back(tester), isTrue, reason: 'l\'app non si chiude');
      expect(find.text('IL TUO PROFILO'), findsNothing);
      expect(find.text('MILANAC PRO CLUB'), findsOneWidget);
    },
  );

  testWidgets(
    'Impostazioni aperte da sole: indietro porta al profilo, poi alla '
    'Home',
    (tester) async {
      final container = await startApp(tester);
      await go(container, tester, '/impostazioni?sezione=notifiche');
      expect(find.text('IMPOSTAZIONI'), findsOneWidget);
      expect(await back(tester), isTrue);
      expect(find.text('IL TUO PROFILO'), findsOneWidget);
      expect(await back(tester), isTrue);
      expect(find.text('MILANAC PRO CLUB'), findsOneWidget);

      // Aperte dal profilo invece tornano indietro come sempre.
      await tester.tap(find.byTooltip('Il tuo profilo').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Impostazioni'));
      await tester.pumpAndSettle();
      expect(await back(tester), isTrue);
      expect(find.text('IL TUO PROFILO'), findsOneWidget);
      expect(await back(tester), isTrue);
      expect(find.text('MILANAC PRO CLUB'), findsOneWidget);
    },
  );

  testWidgets('Editor iniziale del regolamento: indietro vale "Più tardi"; '
      'dal promemoria della Sala Direttivo si torna lì', (tester) async {
    final container = await startApp(
      tester,
      overrides: [
        rulesRepositoryProvider.overrideWithValue(
          DemoRulesRepository.unpublished(),
        ),
      ],
    );
    // Dalla porta d'ingresso del primo Direttivo.
    await go(container, tester, '/regolamento/scrivi');
    expect(find.text('REGOLAMENTO D\'INGRESSO'), findsOneWidget);
    expect(await back(tester), isTrue, reason: 'l\'app non si chiude');
    expect(find.text('MILANAC PRO CLUB'), findsOneWidget);
    expect(container.read(rulesWriteLaterProvider), isTrue);

    // Dal promemoria della Sala Direttivo (aperto con go: niente sotto).
    await go(container, tester, '/direttivo');
    await tester.tap(find.text('Regolamento d\'ingresso da scrivere'));
    await tester.pumpAndSettle();
    expect(find.text('REGOLAMENTO D\'INGRESSO'), findsOneWidget);
    expect(await back(tester), isTrue);
    expect(find.text('REGOLAMENTO D\'INGRESSO'), findsNothing);
    expect(find.text('DA FARE OGGI'), findsOneWidget);

    // Anche "Più tardi" riporta alla Sala Direttivo.
    await tester.tap(find.text('Regolamento d\'ingresso da scrivere'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Più tardi'));
    await tester.pumpAndSettle();
    expect(find.text('DA FARE OGGI'), findsOneWidget);
  });

  testWidgets(
    'Le pagine della Sala Direttivo aperte da una notifica hanno la freccia; '
    'indietro porta alla Sala Direttivo, l\'app non si chiude',
    (tester) async {
      final container = await startApp(tester);
      for (final (path, title) in [
        ('/direttivo/stasera', 'PRESENZE DI STASERA'),
        ('/direttivo/rosa', 'ROSA E SQUADRE'),
      ]) {
        await go(container, tester, path);
        expect(find.text(title), findsOneWidget);
        await tester.tap(find.byTooltip('Indietro'));
        await tester.pumpAndSettle();
        expect(find.text(title), findsNothing);
        expect(find.text('DA FARE OGGI'), findsOneWidget);

        await go(container, tester, path);
        expect(await back(tester), isTrue, reason: 'l\'app non si chiude');
        expect(find.text('DA FARE OGGI'), findsOneWidget);
      }

      // Aperta dalla Sala Direttivo torna indietro come sempre.
      await tester.tap(find.text('Senza risposta stasera'));
      await tester.pumpAndSettle();
      expect(find.text('PRESENZE DI STASERA'), findsOneWidget);
      await tester.tap(find.byTooltip('Indietro'));
      await tester.pumpAndSettle();
      expect(find.text('PRESENZE DI STASERA'), findsNothing);
      expect(find.text('DA FARE OGGI'), findsOneWidget);
    },
  );

  group('notifica toccata ad app aperta', () {
    /// Come fa il sistema quando si tocca una notifica.
    Future<void> tapNotification(WidgetTester tester, String route) async {
      PushService.instance.openRoute(route);
      await tester.pumpAndSettle();
    }

    /// La pagina che si vede davvero, sotto non ne resta un'altra.
    String shown(ProviderContainer container) => container
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .toString();

    /// Apre [page] sopra tutto, come fanno la lavagna, le foto e i fogli.
    void open(ProviderContainer container, Widget page) {
      container
          .read(routerProvider)
          .routerDelegate
          .navigatorKey
          .currentState!
          .push<void>(MaterialPageRoute(builder: (_) => page))
          .ignore();
    }

    testWidgets('fogli e pagine aperti sopra si chiudono: si vede subito la '
        'sezione giusta', (tester) async {
      final container = await startApp(tester);
      await go(container, tester, '/direttivo');
      open(container, const Scaffold(body: Text('Una pagina sopra')));
      await tester.pumpAndSettle();
      final context = tester.element(find.text('Una pagina sopra'));
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => const Text('Un foglio sopra'),
      ).ignore();
      await tester.pumpAndSettle();
      expect(find.text('Un foglio sopra'), findsOneWidget);

      await tapNotification(tester, '/direttivo/stasera');
      expect(find.text('Un foglio sopra'), findsNothing);
      expect(find.text('Una pagina sopra'), findsNothing);
      expect(find.text('PRESENZE DI STASERA').hitTestable(), findsOneWidget);
      expect(shown(container), '/direttivo/stasera');
    });

    testWidgets('un foglio rimasto dentro la scheda che si apre non la copre', (
      tester,
    ) async {
      final container = await startApp(tester);
      await go(container, tester, '/presenze');
      showModalBottomSheet<void>(
        // Il foglio sta nella scheda delle presenze, non sopra tutto.
        context: tester.element(find.byType(PresenzePage)),
        builder: (_) => const Text('Foglio delle presenze'),
      ).ignore();
      await tester.pumpAndSettle();
      await go(container, tester, '/partite');
      await tapNotification(tester, '/presenze?giorno=2027-01-08');
      expect(find.text('Foglio delle presenze'), findsNothing);
      expect(shown(container), '/presenze?giorno=2027-01-08');
    });

    testWidgets('quello che la pagina apre da sola resta aperto: la stanza vocale '
        'della notifica "stanza aperta"', (tester) async {
      final container = await startApp(tester);
      // Con i canali già letti (chat vista prima) si apre nel primo fotogramma.
      await go(container, tester, '/chat');
      await go(container, tester, '/');
      await tapNotification(tester, '/chat/main?stanza=1');
      expect(shown(container), '/chat/main?stanza=1');
      expect(find.byType(VoiceRoomPage), findsOneWidget);
    });

    testWidgets(
      'un modulo con modifiche non salvate chiede prima di uscire, e chi '
      'resta resta',
      (tester) async {
        final container = await startApp(tester);
        await go(container, tester, '/partite');
        showEditorSheet<void>(
          tester.element(find.byType(PartitePage)),
          builder: (_) => EditorSheet(
            title: 'Nuovo evento',
            fields: const [Text('Titolo scritto a metà')],
            changed: () => true,
          ),
        ).ignore();
        await tester.pumpAndSettle();

        await tapNotification(tester, '/presenze');
        expect(find.text('Uscire senza salvare?'), findsOneWidget);
        await tester.tap(find.text('Continua a scrivere'));
        await tester.pumpAndSettle();
        expect(find.text('Titolo scritto a metà'), findsOneWidget);
        expect(shown(container), '/partite');

        await tapNotification(tester, '/presenze');
        await tester.tap(find.widgetWithText(FilledButton, 'Esci'));
        await tester.pumpAndSettle();
        expect(find.text('Titolo scritto a metà'), findsNothing);
        expect(shown(container), '/presenze');
      },
    );

    testWidgets('quello che non si può interrompere resta: la notifica si apre '
        'dopo, da "Apri"', (tester) async {
      final container = await startApp(tester);
      open(
        container,
        const PopScope(
          canPop: false,
          child: Scaffold(body: Text('Foto in salvataggio')),
        ),
      );
      await tester.pumpAndSettle();
      await tapNotification(tester, '/presenze');
      expect(find.text('Foto in salvataggio'), findsOneWidget);
      expect(shown(container), '/');
      expect(find.text('Finisci qui, poi apri la notifica.'), findsOneWidget);

      // Salvata: la pagina si chiude da sola e "Apri" porta alla notifica.
      Navigator.pop(tester.element(find.text('Foto in salvataggio')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apri'));
      await tester.pumpAndSettle();
      expect(shown(container), '/presenze');
    });

    testWidgets('durante l\'intro o davanti a una porta aspetta', (
      tester,
    ) async {
      final container = await startApp(tester);
      // L'accesso è una porta: in demo si può guardare lo stesso.
      await go(container, tester, '/login');
      await tapNotification(tester, '/partite?scheda=risultati');
      expect(shown(container), '/login');
      expect(container.read(pendingRouteProvider), '/partite?scheda=risultati');
      // Una pagina aperta da lì si legge: la notifica aspetta la Home.
      await go(container, tester, '/regolamento');
      expect(shown(container), '/regolamento');
      expect(container.read(pendingRouteProvider), '/partite?scheda=risultati');
      await go(container, tester, '/');
      expect(shown(container), '/partite?scheda=risultati');
      expect(container.read(pendingRouteProvider), isNull);
    });
  });

  testWidgets(
    'App aperta toccando una notifica: la sezione si sa dal primo momento e si '
    'apre dopo l\'intro',
    (tester) async {
      final push = PushService.instance;
      push.onOpenRoute = null;
      push.openRoute('/presenze?giorno=2027-01-08');
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MilanacApp(),
        ),
      );
      // Lo legge anche l'intro, per saltarsi da sola.
      expect(
        container.read(pendingRouteProvider),
        '/presenze?giorno=2027-01-08',
      );
      container.read(introDoneProvider.notifier).complete();
      await tester.pumpAndSettle();
      final router = container.read(routerProvider);
      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        '/presenze?giorno=2027-01-08',
      );
      // Una volta sola: tornando alla Home ci si resta.
      router.go('/');
      await tester.pumpAndSettle();
      expect(router.routerDelegate.currentConfiguration.uri.toString(), '/');
    },
  );

  testWidgets('App aperta da un link: si passa dall\'intro e poi si va lì', (
    tester,
  ) async {
    tester.platformDispatcher.defaultRouteNameTestValue = '/albo-doro';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MilanacApp(),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final router = container.read(routerProvider);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/intro');
    container.read(introDoneProvider.notifier).complete();
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/albo-doro');
  });

  testWidgets('Nuovo evento e nuova partita: indietro chiede prima di perdere '
      'quello che si è scritto', (tester) async {
    final container = await startApp(tester);
    for (final (path, button) in [
      ('/partite', 'Nuovo evento'),
      ('/partite?scheda=risultati', 'Nuova partita'),
    ]) {
      await go(container, tester, path);
      final sheet = find.text(button.toUpperCase());
      Future<void> open() async {
        await tester.tap(find.text(button));
        await tester.pumpAndSettle();
        expect(sheet, findsOneWidget);
      }

      // Senza aver scritto niente si chiude e basta.
      await open();
      expect(await back(tester), isTrue);
      expect(sheet, findsNothing);

      await open();
      await tester.enterText(
        find.widgetWithText(TextField, 'Avversario'),
        'Real Prova',
      );
      expect(await back(tester), isTrue);
      expect(find.text('Uscire senza salvare?'), findsOneWidget);
      await tester.tap(find.text('Continua a scrivere'));
      await tester.pumpAndSettle();
      expect(find.text('Real Prova'), findsWidgets);
      expect(await back(tester), isTrue);
      await tester.tap(find.text('Esci'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.text(button), findsOneWidget);
    }
  });
}
