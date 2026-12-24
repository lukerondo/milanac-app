import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/local_flags.dart';
import 'package:milanac/features/intro/intro_state.dart';
import 'package:milanac/features/musica/soundtrack.dart';
import 'package:milanac/features/novita/startup_sheets.dart';
import 'package:milanac/features/novita/whats_new.dart';
import 'package:milanac/features/walkout/celebrations.dart';
import 'package:milanac/main.dart';

const _music = 'VUOI LA MUSICA DEL CLUB?';

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  final news = parseWhatsNew(File('assets/novita.json').readAsStringSync());
  final newsTitle = news.title.toUpperCase();

  // Quello che resta sul telefono tra un'apertura e l'altra.
  late MemoryFlags flags;
  late MemorySoundtrackStore music;
  setUp(() {
    flags = MemoryFlags()..values['novita_vista'] = news.version;
    music = MemorySoundtrackStore()..values.clear();
  });

  /// Un'apertura dell'app, fino a dopo il momento in cui si apre un foglio. Con [known] il
  /// membro l'aveva già usata su questo telefono.
  Future<ProviderContainer> open(
    WidgetTester tester, {
    bool known = true,
    bool fromNotification = false,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        localFlagsProvider.overrideWithValue(flags),
        soundtrackStoreProvider.overrideWithValue(music),
        startupSheetsEnabledProvider.overrideWithValue(true),
        whatsNewProvider.overrideWith((ref) => news),
      ],
    );
    addTearDown(container.dispose);
    final me = container.read(demoProfileProvider);
    if (known) flags.values[walkoutKey(me.id)] = '85';
    if (fromNotification) {
      container.read(openedFromLinkProvider.notifier).mark();
    }
    container.read(introDoneProvider.notifier).complete();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        key: UniqueKey(),
        container: container,
        child: const MilanacApp(),
      ),
    );
    await tester.pump(StartupSheets.delay);
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'musica del club: si chiede una volta, con il peso scritto; il sì '
    'la scarica',
    (tester) async {
      final c = await open(tester);
      expect(find.text(_music), findsOneWidget);
      expect(find.textContaining('22 MB'), findsOneWidget);
      await tester.tap(find.text('Sì, scaricala'));
      await tester.pumpAndSettle();
      expect(find.text(_music), findsNothing);
      expect(c.read(soundtrackProvider).isClub, isTrue);
      expect(music.values['source'], 'club');
      // L'icona per spegnerla è comparsa in alto.
      expect(find.byTooltip('Metti in muto'), findsOneWidget);

      // Alla riapertura è già lì.
      c.dispose();
      final next = await open(tester);
      expect(find.text(_music), findsNothing);
      expect(find.byTooltip('Metti in muto'), findsOneWidget);
      next.dispose();
    },
  );

  testWidgets('musica del club: il no (o chiudere il foglio) vale per sempre', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('No, grazie'));
    await tester.pumpAndSettle();
    expect(music.values['source'], 'none');
    await open(tester);
    expect(find.text(_music), findsNothing);

    music.values.clear();
    await open(tester);
    expect(find.text(_music), findsOneWidget);
    // Toccando fuori.
    await tester.tapAt(const Offset(180, 40));
    await tester.pumpAndSettle();
    expect(find.text(_music), findsNothing);
    expect(music.values['source'], 'none');
  });

  testWidgets('nessun foglio alla prima apertura (è della propria carta), né arrivando da '
      'una notifica', (tester) async {
    await open(tester, known: false);
    expect(find.byType(BottomSheet), findsNothing);
    await open(tester, fromNotification: true);
    expect(find.byType(BottomSheet), findsNothing);
    // Nessuna risposta data: si chiede alla prossima apertura.
    await open(tester);
    expect(find.text(_music), findsOneWidget);
  });

  testWidgets('il foglio non copre quello che c\'è già sopra la Home', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        localFlagsProvider.overrideWithValue(flags),
        soundtrackStoreProvider.overrideWithValue(music),
        startupSheetsEnabledProvider.overrideWithValue(true),
        whatsNewProvider.overrideWith((ref) => news),
      ],
    );
    addTearDown(container.dispose);
    flags.values[walkoutKey(container.read(demoProfileProvider).id)] = '85';
    container.read(introDoneProvider.notifier).complete();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MilanacApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final home = tester.element(find.byType(NavigationBar));
    showDialog<void>(
      context: home,
      builder: (_) => const AlertDialog(content: Text('Un altro avviso')),
    ).ignore();
    await tester.pump(StartupSheets.delay * 3);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Un altro avviso'), findsOneWidget);
    expect(find.text(_music), findsNothing);
    Navigator.of(home, rootNavigator: true).pop();
    await tester.pump(StartupSheets.delay);
    await tester.pumpAndSettle();
    expect(find.text(_music), findsOneWidget);
  });

  testWidgets('novità: una volta dopo l\'aggiornamento, prima della musica', (
    tester,
  ) async {
    flags.values['novita_vista'] = '1.0';
    await open(tester);
    expect(find.text(newsTitle), findsOneWidget);
    for (final r in news.rows) {
      expect(find.text(r.title), findsOneWidget);
      expect(find.text(r.text), findsOneWidget);
    }
    await tester.tap(find.text('Ho capito'));
    await tester.pumpAndSettle();
    // Un foglio per volta: la domanda sulla musica aspetta la prossima apertura.
    expect(find.byType(BottomSheet), findsNothing);
    await open(tester);
    expect(find.text(newsTitle), findsNothing);
    expect(find.text(_music), findsOneWidget);
  });

  testWidgets('uno per apertura: non ne arriva un altro tornando da una '
      'conversazione aperta da un avviso', (tester) async {
    Future<void> visitChat() async {
      GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/chat/main');
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/chat');
      // Le schede si ricostruiscono: il tempo del foglio parte da qui.
      await tester.pump();
      await tester.pump(StartupSheets.delay * 2);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
    }

    flags.values['novita_vista'] = '1.0';
    await open(tester);
    await tester.tap(find.text('Ho capito'));
    await tester.pumpAndSettle();
    await visitChat();
    expect(find.text(_music), findsNothing);

    // Nemmeno alla prima apertura, che è della propria carta.
    flags.values.clear();
    await open(tester, known: false);
    // Lo segna il walkout di benvenuto.
    flags.values[walkoutKey('demo')] = '85';
    await visitChat();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('il foglio aspetta anche quello aperto dentro una scheda', (
    tester,
  ) async {
    final c = await open(tester, known: false);
    c.dispose();
    flags.values[walkoutKey('demo')] = '85';
    final container = ProviderContainer(
      overrides: [
        localFlagsProvider.overrideWithValue(flags),
        soundtrackStoreProvider.overrideWithValue(music),
        startupSheetsEnabledProvider.overrideWithValue(true),
        whatsNewProvider.overrideWith((ref) => news),
      ],
    );
    addTearDown(container.dispose);
    container.read(introDoneProvider.notifier).complete();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        key: UniqueKey(),
        container: container,
        child: const MilanacApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    // Un foglio sul navigatore della scheda, non su quello di tutta l'app.
    final inTab = tester.element(
      find
          .descendant(
            of: find.byType(StartupSheets),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    showModalBottomSheet<void>(
      context: inTab,
      builder: (_) => const Text('Che cosa stavo facendo'),
    ).ignore();
    await tester.pump(StartupSheets.delay * 3);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Che cosa stavo facendo'), findsOneWidget);
    expect(find.text(_music), findsNothing);
    Navigator.of(inTab).pop();
    await tester.pump(StartupSheets.delay);
    await tester.pumpAndSettle();
    expect(find.text(_music), findsOneWidget);
  });

  testWidgets(
    'novità: chi aveva l\'app prima che ci fosse il foglio le vede; chi '
    'la installa adesso no, nemmeno dopo',
    (tester) async {
      flags.values.remove('novita_vista');
      await open(tester);
      expect(find.text(newsTitle), findsOneWidget);

      flags.values.clear();
      await open(tester, known: false);
      expect(find.text(newsTitle), findsNothing);
      await open(tester);
      expect(find.text(newsTitle), findsNothing);
    },
  );

  testWidgets('novità: arrivando da una notifica si vedono la volta dopo', (
    tester,
  ) async {
    flags.values.remove('novita_vista');
    await open(tester, fromNotification: true);
    expect(find.text(newsTitle), findsNothing);
    await open(tester);
    expect(find.text(newsTitle), findsOneWidget);
  });
}
