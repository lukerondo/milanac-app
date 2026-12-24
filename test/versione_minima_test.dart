import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/app_version.dart';
import 'package:milanac/core/router.dart';
import 'package:milanac/features/intro/intro_state.dart';
import 'package:milanac/main.dart';

const _title = 'AGGIORNA L\'APP';

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  // Quello che risponde il server, e quante volte glielo si è chiesto.
  Future<int?> Function() answer = () async => null;
  var asked = 0;
  setUp(() {
    answer = () async => null;
    asked = 0;
  });

  ProviderContainer container({int? mine = 263581412}) {
    final c = ProviderContainer(
      overrides: [
        publishedBuildProvider.overrideWithValue(mine),
        minimumBuildProvider.overrideWithValue(() {
          asked++;
          return answer();
        }),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> leaveAndReturn(WidgetTester tester) async {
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
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<ProviderContainer> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = container();
    c.read(introDoneProvider.notifier).complete();
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const MilanacApp()),
    );
    await tester.pumpAndSettle();
    return c;
  }

  test('si ferma solo chi è sotto il minimo; di serie, senza rete o con un '
      'server vecchio si entra', () async {
    Future<bool> blocked(FutureOr<int?> Function() reply) {
      answer = () async => reply();
      return container().read(updateRequiredProvider.future);
    }

    expect(await blocked(() => null), isFalse);
    expect(await blocked(() => 263581411), isFalse);
    expect(await blocked(() => 263581412), isFalse);
    expect(await blocked(() => 263581413), isTrue);
    expect(
      await blocked(() => throw const SocketException('niente rete')),
      isFalse,
    );
  });

  test('i numeri di build veri si riconoscono, quelli di sviluppo no', () {
    final number =
        Process.runSync('tools/numero_build.sh', []).stdout as String;
    expect(isPublishedBuild(number.trim()), isTrue, reason: number);
    for (final n in ['', '1', '5', '26122414']) {
      expect(isPublishedBuild(n), isFalse, reason: n);
    }
  });

  test('build di sviluppo, browser e demo: non si chiede nemmeno', () async {
    // Qui siamo in una build di sviluppo: il numero non c'è.
    expect(ProviderContainer.test().read(publishedBuildProvider), isNull);
    answer = () async => 999999999;
    expect(
      await container(mine: null).read(updateRequiredProvider.future),
      isFalse,
    );
    expect(asked, 0);
  });

  testWidgets('sotto il minimo c\'è solo "Aggiorna l\'app", anche aprendo una '
      'notifica; tolto il minimo si torna dove si voleva andare', (
    tester,
  ) async {
    answer = () async => 263581413;
    final opened = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        opened.add((call.arguments as Map)['url'] as String);
        return true;
      },
    );
    final c = await start(tester);
    expect(find.text(_title), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    c.read(routerProvider).go('/presenze');
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);

    await tester.tap(find.text('Apri il Play Store'));
    await tester.pumpAndSettle();
    expect(opened, [
      'https://play.google.com/store/apps/details?id=com.milanacproclub.milanac',
    ]);

    // Chi era fermo si ricontrolla appena torna.
    answer = () async => null;
    await leaveAndReturn(tester);
    expect(find.text(_title), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('non fa aspettare la fine dell\'intro', (tester) async {
    answer = () async => 263581413;
    final c = container();
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const MilanacApp()),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(c.read(introDoneProvider), isFalse);
    expect(find.text(_title), findsOneWidget);
    // Un lettore video mai nato non deve lasciare niente in sospeso.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('il server risponde tardi: intanto si entra, e il minimo vale '
      'appena arriva', (tester) async {
    final late = Completer<int?>();
    answer = () => late.future;
    await start(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    late.complete(263581413);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('tornando nell\'app si ricontrolla solo se non si era riusciti a '
      'sapere', (tester) async {
    answer = () async => throw const SocketException('niente rete');
    await start(tester);
    expect(asked, 1);
    answer = () async => 263581412;
    await leaveAndReturn(tester);
    expect(asked, 2);
    await leaveAndReturn(tester);
    expect(asked, 2, reason: 'era a posto: tra sei ore');
  });

  test('su iPhone si passa da TestFlight finché non c\'è l\'App Store', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final source = ProviderContainer.test().read(updateSourceProvider);
    expect(source.button, 'Apri TestFlight');
    expect(source.url.scheme, 'itms-beta');
  });
}
