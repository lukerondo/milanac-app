import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/audio_focus.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/local_flags.dart';
import 'package:milanac/core/router.dart';
import 'package:milanac/features/carta/carta_page.dart';
import 'package:milanac/features/chat/channel_page.dart';
import 'package:milanac/features/chat/chat_repository.dart';
import 'package:milanac/features/chat/voice_player.dart';

import 'chat_test.dart'
    show FakeAudioPlayer, openChannel, openSearch, searchFor, startChat;
import 'helpers.dart';
import 'home_test.dart' show todayAt;

/// [count] messaggi in Generale, uno al minuto: "Messaggio 1" è il più vecchio. Il più
/// recente risponde a [quoting].
DemoChatRepository longChat(int count, {int quoting = 1}) => DemoChatRepository(
  messages: [
    for (var i = 1; i <= count; i++)
      ChatMessage(
        id: 'g$i',
        channelId: 'c-main',
        authorId: i.isEven ? 'p2' : 'p3',
        body: i == count ? 'Rispondo a quello' : 'Messaggio $i',
        replyTo: i == count ? 'g$quoting' : null,
        createdAt: todayAt(19).subtract(Duration(minutes: count - i)),
      ),
  ],
);

/// Il messaggio (non la sua citazione) è sullo schermo.
Finder shown(String text) => find.text(text).hitTestable();

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  group('andare a un messaggio', () {
    testWidgets('toccando la citazione, anche se è molti schermi più su', (
      tester,
    ) async {
      await startChat(tester, repo: longChat(48));
      await openChannel(tester, 'Generale');
      expect(find.text('Messaggio 1'), findsOneWidget); // la citazione
      await tester.tap(find.text('Messaggio 1'));
      await tester.pumpAndSettle();
      expect(shown('Messaggio 1'), findsOneWidget);
      expect(shown('Rispondo a quello'), findsNothing);
      expect(find.byTooltip('Torna in fondo'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('di una pagina precedente: la carica e ci va', (tester) async {
      await startChat(tester, repo: longChat(130, quoting: 20));
      await openChannel(tester, 'Generale');
      await tester.tap(find.text('Messaggio 20'));
      await tester.pumpAndSettle();
      expect(shown('Messaggio 20'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('troppo vecchio: si legge per intero in un foglio', (
      tester,
    ) async {
      await startChat(tester, repo: longChat(300, quoting: 5));
      await openChannel(tester, 'Generale');
      await tester.tap(find.text('Messaggio 5'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Messaggio 5')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Luca Bianchi')),
        findsOneWidget,
      );
    });

    testWidgets('dalla ricerca: il canale si apre su quel messaggio', (
      tester,
    ) async {
      await startChat(tester, repo: longChat(130));
      await openSearch(tester);
      await searchFor(tester, 'Messaggio 33');
      await tester.tap(
        find.textContaining('Messaggio 33', findRichText: true).last,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ChannelPage), findsOneWidget);
      expect(shown('Messaggio 33'), findsOneWidget);
      expect(shown('Rispondo a quello'), findsNothing);
    });

    testWidgets('schermo largo: nel canale già aperto resta quello che si '
        'scriveva', (tester) async {
      await startChat(tester, repo: longChat(48));
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      await goToPath(tester, '/chat/main');
      await tester.enterText(find.byType(TextField), 'A metà');
      await tester.tap(find.byTooltip('Cerca nei messaggi'));
      await tester.pumpAndSettle();
      await searchFor(tester, 'Messaggio 7');
      await tester.tap(
        find.textContaining('Messaggio 7', findRichText: true).last,
      );
      await tester.pumpAndSettle();
      expect(shown('Messaggio 7'), findsOneWidget);
      expect(shown('Rispondo a quello'), findsNothing);
      expect(find.text('A metà'), findsOneWidget);

      // Tornati in fondo, la stessa ricerca ci riporta lì.
      await tester.tap(find.byTooltip('Torna in fondo'));
      await tester.pumpAndSettle();
      expect(shown('Messaggio 7'), findsNothing);
      await tester.tap(find.byTooltip('Cerca nei messaggi'));
      await tester.pumpAndSettle();
      await searchFor(tester, 'Messaggio 7');
      await tester.tap(
        find.textContaining('Messaggio 7', findRichText: true).last,
      );
      await tester.pumpAndSettle();
      expect(shown('Messaggio 7'), findsOneWidget);
      expect(find.text('A metà'), findsOneWidget);
    });

    testWidgets('eliminato o di una persona bloccata: lo si dice', (
      tester,
    ) async {
      final repo = longChat(10);
      await repo.setBlocked('p3', true);
      final container = await startChat(tester, repo: repo);
      final router = container.read(routerProvider);
      unawaited(router.push('/chat/main?messaggio=mai-visto'));
      await tester.pumpAndSettle();
      expect(find.text('Il messaggio non c\'è più.'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      unawaited(router.push('/chat/main?messaggio=g3'));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(
        find.text('Il messaggio è di una persona che hai bloccato.'),
        findsOneWidget,
      );
    });
  });

  testWidgets(
    'trascinando un messaggio verso destra si risponde; un trascinamento '
    'corto non fa niente',
    (tester) async {
      await startChat(tester);
      await openChannel(tester, 'Generale');
      final message = find.text('Ci sono 💪');
      await tester.drag(message, const Offset(50, 0));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Annulla risposta'), findsNothing);
      final before = tester.getTopLeft(message);
      await tester.drag(message, const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(find.text('Rispondi a Luca Bianchi'), findsOneWidget);
      // Si può scrivere subito.
      final input = tester.widget<TextField>(find.byType(TextField)).focusNode!;
      expect(input.hasFocus, isTrue);
      // Lasciato il dito, il messaggio torna al suo posto.
      expect(tester.getTopLeft(message.first).dx, before.dx);

      // Lo stesso scegliendo "Rispondi" dal menu.
      await tester.tap(find.byTooltip('Annulla risposta'));
      input.unfocus();
      await tester.pumpAndSettle();
      await tester.longPress(message);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rispondi'));
      await tester.pumpAndSettle();
      expect(find.text('Rispondi a Luca Bianchi'), findsOneWidget);
      expect(input.hasFocus, isTrue);
    },
  );

  testWidgets('se arriva un messaggio mentre si trascina, si risponde a quello '
      'preso e non a quello che ne prende il posto', (tester) async {
    final repo = DemoChatRepository();
    await startChat(tester, repo: repo);
    await openChannel(tester, 'Generale');
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Ci sono 💪')),
    );
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(const Offset(70, 0));
    await tester.pump();
    repo.receive(
      ChatMessage(
        id: 'nuovo',
        channelId: 'c-main',
        authorId: 'p2',
        body: 'Eccomi',
        createdAt: todayAt(23),
      ),
    );
    await tester.pumpAndSettle();
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('Rispondi a Luca Bianchi'), findsOneWidget);
    expect(find.text('Eccomi'), findsOneWidget);
  });

  testWidgets(
    'in Comunicazioni, dove scrive solo il Direttivo, non si risponde '
    'nemmeno trascinando',
    (tester) async {
      await startChat(
        tester,
        repo: DemoChatRepository(
          messages: [
            ChatMessage(
              id: 'a1',
              channelId: 'c-comunicazioni',
              authorId: 'p2',
              body: 'Domani si gioca',
              createdAt: todayAt(19),
            ),
          ],
        ),
        overrides: [
          profileProvider.overrideWith(
            (ref) => Stream<Profile?>.value(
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
      await openChannel(tester, 'Comunicazioni');
      await tester.drag(find.text('Domani si gioca'), const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Annulla risposta'), findsNothing);
    },
  );

  testWidgets('quello che si stava scrivendo si ritrova tornando nel canale', (
    tester,
  ) async {
    await startChat(tester);
    await openChannel(tester, 'Generale');
    await tester.enterText(find.byType(TextField), 'Arrivo alle');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Indietro'));
    await tester.pumpAndSettle();
    await openChannel(tester, 'MILANAC');
    expect(find.text('Arrivo alle'), findsNothing);
    await tester.tap(find.byTooltip('Indietro'));
    await tester.pumpAndSettle();
    await openChannel(tester, 'Generale');
    expect(find.text('Arrivo alle'), findsOneWidget);
    // Inviato, non torna più.
    await tester.tap(find.byTooltip('Invia'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Indietro'));
    await tester.pumpAndSettle();
    await openChannel(tester, 'Generale');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('toccando la foto o il nome di chi scrive si apre la sua carta; '
      'tenendo premuto il nome resta il menu', (tester) async {
    await startChat(tester);
    await openChannel(tester, 'Generale');
    await tester.tap(find.bySemanticsLabel('Carta di Luca Bianchi').last);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerCardPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Luca Bianchi').first);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerCardPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Luca Bianchi').first);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerCardPage), findsNothing);
    expect(find.text('Rispondi'), findsOneWidget);
  });

  testWidgets('la foto si apre a tutto schermo: due tocchi la ingrandiscono, '
      '"Chiudi" la chiude', (tester) async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    await startChat(
      tester,
      repo: DemoChatRepository(
        messages: [
          ChatMessage(
            id: 'f1',
            channelId: 'c-main',
            authorId: 'p2',
            localImage: png,
            createdAt: todayAt(19),
          ),
        ],
      ),
    );
    await openChannel(tester, 'Generale');
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Foto',
      ),
      findsOneWidget,
    );
    // Nei test la foto non si decodifica (è alta zero): il tocco si chiama a mano.
    tester
        .widget<GestureDetector>(
          find
              .ancestor(
                of: find.byWidgetPredicate(
                  (w) => w is Image && w.fit == BoxFit.cover,
                ),
                matching: find.byType(GestureDetector),
              )
              .first,
        )
        .onTap!();
    await tester.pumpAndSettle();
    final viewer = find.byType(InteractiveViewer);
    // Grande quanto lo schermo, non quanto la foto: ingrandita si vede dappertutto.
    expect(tester.getSize(viewer), const Size(360, 780));
    double scale() => tester
        .widget<InteractiveViewer>(viewer)
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    Future<void> doubleTap() async {
      await tester.tapAt(const Offset(100, 300));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(100, 300));
      await tester.pumpAndSettle();
    }

    await doubleTap();
    expect(scale(), 2.5);
    await doubleTap();
    expect(scale(), 1);
    await tester.tap(find.byTooltip('Chiudi la foto'));
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
  });

  group('vocali', () {
    late FakeAudioPlayer player;
    late MemoryFlags flags;

    Future<ProviderContainer> listen(WidgetTester tester) async {
      player = FakeAudioPlayer();
      final container = await startChat(
        tester,
        overrides: [
          voiceAudioPlayerFactoryProvider.overrideWithValue(() => player),
          chatAudioUrlProvider.overrideWith(
            (ref, _) => 'https://chat/voce.m4a',
          ),
          localFlagsProvider.overrideWithValue(flags),
        ],
      );
      await openChannel(tester, 'Generale');
      await tester.tap(find.byTooltip('Ascolta il vocale'));
      await tester.pumpAndSettle();
      return container;
    }

    setUp(() => flags = MemoryFlags());

    testWidgets('1x, 1,5x, 2x: la velocità scelta resta sul telefono', (
      tester,
    ) async {
      await listen(tester);
      expect(find.text('1x'), findsOneWidget);
      await tester.tap(find.text('1x'));
      await tester.pumpAndSettle();
      expect(find.text('1,5x'), findsOneWidget);
      expect(player.speed, 1.5);
      await tester.tap(find.text('1,5x'));
      await tester.pumpAndSettle();
      expect(find.text('2x'), findsOneWidget);
      expect(player.speed, 2);

      // Al prossimo avvio il vocale parte già così.
      await tester.pumpWidget(const SizedBox());
      await listen(tester);
      expect(find.text('2x'), findsOneWidget);
      expect(player.speed, 2);
      await tester.tap(find.text('2x'));
      await tester.pumpAndSettle();
      expect(player.speed, 1);
    });

    /// Tre vocali di fila, un testo e un altro vocale; in MILANAC solo un vocale.
    Future<ProviderContainer> row(WidgetTester tester) {
      player = FakeAudioPlayer();
      ChatMessage voice(int n, {String channel = 'c-main', String? body}) =>
          ChatMessage(
            id: 'v$n',
            channelId: channel,
            authorId: 'p2',
            body: body,
            audioPath: body == null ? '$n.m4a' : null,
            durationS: body == null ? 5 : null,
            createdAt: todayAt(19).add(Duration(minutes: n)),
          );
      return startChat(
        tester,
        repo: DemoChatRepository(
          messages: [
            voice(1),
            voice(2),
            voice(3),
            voice(4, body: 'Sentiti?'),
            voice(5),
            voice(6, channel: 'c-milanac'),
          ],
        ),
        overrides: [
          voiceAudioPlayerFactoryProvider.overrideWithValue(() => player),
          chatAudioUrlProvider.overrideWith(
            (ref, path) => 'https://chat/$path',
          ),
          localFlagsProvider.overrideWithValue(flags),
        ],
      );
    }

    testWidgets('finito un vocale parte quello subito dopo, e poi basta', (
      tester,
    ) async {
      final container = await row(tester);
      await openChannel(tester, 'Generale');
      (String?, bool) now() {
        final s = container.read(voicePlayerProvider);
        return (s.playingId, s.playing);
      }

      await tester.tap(find.byTooltip('Ascolta il vocale').last);
      await tester.pumpAndSettle();
      expect(now(), ('v1', true));
      // La musica di sottofondo non riparte nell'attesa del vocale dopo.
      final music = <bool>[];
      container.listen(
        audioFocusProvider,
        (_, uses) => music.add(uses.isEmpty),
      );
      player.finishPlaying();
      await tester.pumpAndSettle();
      expect(now(), ('v2', true));
      expect(music, isNot(contains(true)));

      // Messo in pausa non è finito.
      await tester.tap(find.byTooltip('Metti in pausa'));
      await tester.pumpAndSettle();
      expect(now(), ('v2', false));
      // Dal più recente: il quinto, il terzo, il secondo.
      await tester.tap(find.byTooltip('Ascolta il vocale').at(2));
      await tester.pumpAndSettle();
      player.finishPlaying();
      await tester.pumpAndSettle();
      expect(now(), ('v3', true));

      // Dopo c'è un testo: il vocale più avanti non parte, e la musica può tornare.
      player.finishPlaying();
      await tester.pumpAndSettle();
      expect(now(), ('v3', false));
      expect(player.loaded, [
        for (final n in [1, 2, 3]) 'https://chat/$n.m4a',
      ]);
      expect(container.read(audioFocusProvider), isEmpty);
    });

    testWidgets('un vocale che finisce mentre si guarda un altro canale non ne '
        'fa partire altri', (tester) async {
      final container = await row(tester);
      await openChannel(tester, 'Generale');
      await tester.tap(find.byTooltip('Ascolta il vocale').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Indietro'));
      await tester.pumpAndSettle();
      await openChannel(tester, 'MILANAC');
      player.finishPlaying();
      await tester.pumpAndSettle();
      expect(container.read(voicePlayerProvider).playing, isFalse);
      expect(player.loaded, ['https://chat/1.m4a']);
    });

    testWidgets('toccando l\'onda si salta in quel punto; con il lettore di '
        'schermo cinque secondi alla volta', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await listen(tester);
      final track = find.bySemanticsLabel('Punto del vocale');
      await tester.tapAt(tester.getCenter(track));
      await tester.pumpAndSettle();
      expect(player.sought, const Duration(seconds: 6));
      expect(
        container.read(voicePlayerProvider).position,
        const Duration(seconds: 6),
      );
      expect(find.text('0:06'), findsOneWidget);
      final node = tester.getSemantics(track);
      expect(node.value, '0:06 di 0:12');
      node.owner!.performAction(node.id, SemanticsAction.decrease);
      await tester.pumpAndSettle();
      expect(player.sought, const Duration(seconds: 1));
      handle.dispose();
    });
  });
}
