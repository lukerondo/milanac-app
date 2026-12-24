import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/audio_focus.dart';
import 'package:milanac/core/clock.dart';
import 'package:milanac/core/local_flags.dart';
import 'package:milanac/core/phone_audio.dart';
import 'package:milanac/core/router.dart';
import 'package:milanac/features/intro/intro_page.dart';
import 'package:milanac/features/intro/intro_state.dart';
import 'package:milanac/main.dart';
import 'package:milanac/shared/gold_loader.dart';
// Il lettore finto prende il posto di quello del telefono.
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'helpers.dart';

/// Il lettore video del telefono, finto: segna quello che gli si chiede.
class _Video extends VideoPlayerPlatform {
  _Video({this.ready});
  final calls = <String>[];
  final _events = StreamController<VideoEvent>.broadcast();

  /// Quando il video è pronto (null = subito).
  final Future<void>? ready;

  @override
  Future<void> init() async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async =>
      calls.add('insieme ad altri: $mixWithOthers');
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    calls.add('video');
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) async* {
    await ready;
    yield VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 20),
      size: const Size(1080, 1920),
    );
    yield* _events.stream;
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add('volume ${volume.round()}');
  @override
  Future<void> play(int playerId) async => calls.add('parte');
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> dispose(int playerId) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.expand();
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  late MemoryFlags flags;
  setUp(() => flags = MemoryFlags());

  /// Un'apertura dell'app: la pagina dell'intro da sola.
  Future<ProviderContainer> open(
    WidgetTester tester, {
    String now = '2026-12-24T21:00',
    String? notification,
    PhoneAudio phone = (busy: false, silenced: false),
  }) async {
    final container = ProviderContainer(
      overrides: [
        localFlagsProvider.overrideWithValue(flags),
        clockProvider.overrideWithValue(() => DateTime.parse('${now}Z')),
        phoneAudioProvider.overrideWithValue(() async => phone),
      ],
    );
    addTearDown(container.dispose);
    if (notification != null) {
      container.read(pendingRouteProvider.notifier).set(notification);
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: IntroPage(key: UniqueKey())),
      ),
    );
    await tester.pump();
    return container;
  }

  Future<void> choose(IntroFrequency f) async {
    final c = ProviderContainer(
      overrides: [localFlagsProvider.overrideWithValue(flags)],
    );
    await c.read(introFrequencyProvider.notifier).set(f);
    c.dispose();
  }

  /// Senza intro: solo stemma e attesa, e in un secondo si entra.
  Future<void> expectShort(WidgetTester tester, ProviderContainer c) async {
    expect(find.text('Salta'), findsNothing);
    expect(find.text('MILANO SIAMO NOI'), findsNothing);
    expect(find.byType(GoldLoader), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(c.read(introDoneProvider), isTrue);
    // Il profilo può tardare: si resta sull'attesa, senza far comparire l'intro.
    await tester.pump();
    expect(find.text('Un attimo…'), findsNothing);
  }

  testWidgets('di serie l\'intro si vede a ogni apertura', (tester) async {
    for (var i = 0; i < 2; i++) {
      final c = await open(tester);
      expect(find.text('MILANO SIAMO NOI'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(c.read(introDoneProvider), isFalse);
    }
  });

  testWidgets('"Mai": niente intro, si entra subito', (tester) async {
    await choose(IntroFrequency.mai);
    final c = await open(tester);
    await expectShort(tester, c);
    expect(c.read(openedFromLinkProvider), isFalse);
  });

  testWidgets('"Una volta al giorno": conta il giorno italiano', (
    tester,
  ) async {
    await choose(IntroFrequency.giorno);
    await open(tester, now: '2026-12-24T21:00');
    expect(find.text('Salta'), findsOneWidget);
    // Le 23:59 in Italia: è ancora lo stesso giorno.
    await expectShort(tester, await open(tester, now: '2026-12-24T22:59'));
    // Mezzanotte e un minuto in Italia (per il server è ancora il 24).
    await open(tester, now: '2026-12-24T23:01');
    expect(find.text('Salta'), findsOneWidget);
  });

  testWidgets('da una notifica l\'intro si salta, anche se arriva a intro '
      'iniziata', (tester) async {
    var c = await open(tester, notification: '/presenze');
    await expectShort(tester, c);
    expect(c.read(openedFromLinkProvider), isTrue);
    // La sezione chiesta aspetta il router.
    expect(c.read(pendingRouteProvider), '/presenze');

    c = await open(tester);
    expect(find.text('Salta'), findsOneWidget);
    c.read(pendingRouteProvider.notifier).set('/chat/generale');
    await tester.pump();
    expect(c.read(introDoneProvider), isTrue);
    expect(c.read(openedFromLinkProvider), isTrue);
  });

  testWidgets('il video non ferma la musica del telefono; se suona già altro o '
      'è in silenzioso parte senza audio', (tester) async {
    final before = VideoPlayerPlatform.instance;
    addTearDown(() => VideoPlayerPlatform.instance = before);
    Future<List<String>> calls(PhoneAudio phone) async {
      final video = _Video();
      VideoPlayerPlatform.instance = video;
      await open(tester, phone: phone);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      return video.calls;
    }

    expect(await calls((busy: false, silenced: false)), [
      'insieme ad altri: true',
      'video',
      'volume 1',
      'volume 1',
      'parte',
    ]);
    for (final phone in [
      (busy: true, silenced: false),
      (busy: false, silenced: true),
    ]) {
      final asked = await calls(phone);
      expect(asked.first, 'insieme ad altri: true');
      expect(asked.where((c) => c.startsWith('volume')).last, 'volume 0');
      expect(asked.last, 'parte');
    }
    // È il telefono a volerlo, non una scelta: la prossima volta i cori tornano.
    expect(flags.values[IntroPage.mutedFlag], isNull);
  });

  testWidgets('saltata mentre il video si prepara: poi non parte', (
    tester,
  ) async {
    final before = VideoPlayerPlatform.instance;
    addTearDown(() => VideoPlayerPlatform.instance = before);
    final ready = Completer<void>();
    final video = _Video(ready: ready.future);
    VideoPlayerPlatform.instance = video;
    // Il profilo non è ancora arrivato: la pagina resta aperta.
    final c = await open(tester);
    await tester.tap(find.text('Salta'));
    await tester.pump();
    expect(c.read(introDoneProvider), isTrue);
    expect(find.text('Un attimo…'), findsOneWidget);
    ready.complete();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(video.calls, contains('video'));
    expect(video.calls, isNot(contains('parte')));
    // Intanto lo stemma c'è, e la barra va avanti.
    final crest = find.ancestor(
      of: find.byType(Image),
      matching: find.byType(FadeTransition),
    );
    expect(tester.widget<FadeTransition>(crest.first).opacity.value, 1);
  });

  testWidgets('Impostazioni: ogni quanto si vede l\'intro, e "Rivedi l\'intro" '
      'che poi torna indietro', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [localFlagsProvider.overrideWithValue(flags)],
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
    await goToSection(tester, 'Impostazioni');
    await scrollAndTap(tester, find.text('Intro del club'));
    expect(find.text('INTRO DEL CLUB'), findsOneWidget);
    await tester.tap(find.text('Una volta al giorno'));
    await tester.pumpAndSettle();
    expect(find.text('INTRO DEL CLUB'), findsNothing);
    expect(find.text('Una volta al giorno'), findsOneWidget);
    expect(flags.values['intro_frequenza'], 'giorno');

    // Rivederla ferma la musica del club, e "Chiudi" riporta qui.
    Future<void> replay() async {
      await tester.tap(find.text('Intro del club'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rivedi l\'intro'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('MILANO SIAMO NOI'), findsOneWidget);
      expect(container.read(audioFocusProvider), {AudioUse.intro});
    }

    await replay();
    await tester.tap(find.text('Chiudi'));
    await tester.pumpAndSettle();
    expect(find.text('MILANO SIAMO NOI'), findsNothing);
    expect(find.text('IMPOSTAZIONI'), findsOneWidget);
    expect(container.read(audioFocusProvider), isEmpty);

    // Anche da sola, a intro finita, senza chiudere le Impostazioni.
    await replay();
    await tester.pumpAndSettle();
    expect(find.text('IMPOSTAZIONI'), findsOneWidget);
    expect(container.read(audioFocusProvider), isEmpty);
    // Rivista a mano: non conta come intro di oggi.
    expect(flags.values['intro_vista'], isNull);
  });
}
