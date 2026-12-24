import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/albo_doro/won_trophies.dart';
import 'package:milanac/features/carta/card_stats.dart';
import 'package:milanac/features/carta/club_numbers.dart';
import 'package:milanac/features/carta/fut_card.dart';
import 'package:milanac/features/carta/fut_stats.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';
import 'package:milanac/features/traguardi/achievements.dart';
import 'package:milanac/features/traguardi/achievements_view.dart';
import 'package:milanac/features/traguardi/player_stats.dart';

import 'helpers.dart';
import 'home_test.dart';

Member _member({int? overall = 70, String? playStyle, String? motto}) => Member(
  id: 'x',
  displayName: 'Marco Rossi',
  role: ClubRole.giocatore,
  joinedAt: DateTime(2025),
  fieldPosition: 'ATT',
  overall: overall,
  playStyle: playStyle,
  motto: motto,
);

List<AchievementProgress> _progress({
  int goals = 0,
  int nights = 0,
  int months = 0,
  int overall = 70,
}) => progressFor(
  _member(overall: overall),
  CardStats(
    presence: 0,
    punctuality: null,
    nights: nights,
    goals: goals,
    months: months,
    winRate: null,
  ),
  PlayerStats(presences: nights),
);

/// Tutti i testi scritti sulla carta grande.
List<String?> _onCard(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(
    find.descendant(of: find.byType(FutCard), matching: find.byType(Text)),
  ))
    t.data,
];

Future<void> _show(WidgetTester tester, Widget child) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: Center(child: child)),
    ),
  ),
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  group('Il prossimo traguardo', () {
    test('è il più vicino tra quelli che si contano', () {
      expect(
        nextAchievement(_progress(goals: 8, nights: 12)),
        'Bomber, mancano 2 gol',
      );
      expect(
        nextAchievement(_progress(goals: 9, nights: 12)),
        'Bomber, manca 1 gol',
      );
      expect(
        nextAchievement(_progress(nights: 49)),
        'Colonna del club, manca 1 serata',
      );
    });

    test(
      'non propone quello che decide il Direttivo né quelli da una volta',
      () {
        // A 84 su 85 Fuoriclasse sembrerebbe a un passo.
        expect(
          nextAchievement(_progress(nights: 1, overall: 84)),
          'Presenza fissa, mancano 9 serate',
        );
        // Tutti quelli che si contano sono presi.
        expect(
          nextAchievement(_progress(goals: 30, nights: 120, months: 20)),
          isNull,
        );
      },
    );

    test('in vetrina prima le medaglie prese, dalla più rara, poi le più '
        'vicine', () {
      final list = sortedForShow(_progress(goals: 25, nights: 40, months: 2));
      expect(
        [for (final p in list.take(5)) p.achievement.id],
        [
          'gol_25', 'gol_10', 'gol_1', 'presenze_10', // prese
          'presenze_50', // 40 su 50
        ],
      );
      // In fondo quelli che non si contano.
      expect(
        [for (final p in list.skip(7)) p.achievement.id],
        unorderedEquals([
          'svizzero',
          'carta_settimana',
          'blu_elettrico',
          'fuoriclasse',
        ]),
      );
    });
  });

  testWidgets('"Condividi la carta" sta in fondo e funziona anche con la carta '
      'fuori dallo schermo', (tester) async {
    final shares = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(share, (call) async {
      shares.add(call);
      return 'dev.fluttercommunity.plus/share/success';
    });
    messenger.setMockMethodCallHandler(
      paths,
      (_) async => Directory.systemTemp.path,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(share, null);
      messenger.setMockMethodCallHandler(paths, null);
    });
    await startAppAt(tester, todayAt(17));
    tester.view.physicalSize = const Size(360 * 3, 640 * 3);
    await tester.pumpAndSettle();
    await goToPath(tester, '/profilo');
    final button = find.text('Condividi la carta');
    await Scrollable.ensureVisible(tester.element(button), alignment: .1);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(FutCard).first).bottom, lessThan(0));
    await tester.runAsync(() async {
      await tester.tap(button);
      for (var i = 0; i < 40 && shares.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(shares, hasLength(1));
    expect(find.textContaining('Condivisione non riuscita'), findsNothing);
  });

  test('Presenze: chi non ha ancora avuto una serata non è a zero', () {
    final member = Member(
      id: 'n',
      displayName: 'Appena Entrato',
      role: ClubRole.giocatore,
      joinedAt: DateTime(2026, 12, 21),
    );
    CardStats stats(List<AttendanceEntry> answers) => CardStats.of(
      member,
      roster: [member],
      matches: const [],
      attendance: answers,
      now: DateTime(2026, 12, 22),
    );
    expect(stats(const []).presence, isNull);
    expect(
      stats([
        AttendanceEntry(
          playerId: 'n',
          date: DateTime(2026, 12, 21),
          status: AttendanceStatus.assente,
        ),
      ]).presence,
      0,
    );
  });

  testWidgets('Anelli: senza dati un trattino, non 0%', (tester) async {
    await _show(
      tester,
      const ClubNumbers(
        stats: CardStats(
          presence: 0,
          punctuality: null,
          nights: 1,
          goals: 0,
          months: 1,
          winRate: 50,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('–'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('Serata'), findsOneWidget);
    expect(find.text('Mese'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Puntualità: ancora nessun dato'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Vittorie 50%'), findsOneWidget);
  });

  testWidgets('Una medaglia da prendere mostra la sua icona e a che punto è, '
      'non un lucchetto', (tester) async {
    await startAppAt(tester, todayAt(17));
    await goToSection(tester, 'La mia carta');
    expect(find.byIcon(Icons.lock_rounded), findsNothing);
    final locked = tester
        .widgetList<BadgeIcon>(find.byType(BadgeIcon))
        .where((b) => !b.unlocked);
    expect(
      locked.any((b) => b.fraction > 0 && b.fraction < 1),
      isTrue,
      reason: 'l\'anello dice quanto manca',
    );
  });

  testWidgets('Senza nessuna statistica la carta non ha trattini: archetipo, '
      'motto o squadra', (tester) async {
    Future<List<String?>> card(Member m) async {
      await _show(tester, SizedBox(width: 210, child: FutCard(member: m)));
      return _onCard(tester);
    }

    var texts = await card(
      _member(playStyle: 'Regista', motto: 'Sempre avanti'),
    );
    expect(texts, contains('REGISTA'));
    expect(texts, isNot(contains('–')));
    expect(texts, isNot(contains('VEL')));

    texts = await card(_member(motto: 'Sempre avanti'));
    expect(texts, contains('«Sempre avanti»'));
    texts = await card(_member());
    expect(texts, contains(Team.milanac.label));

    // Ne basta una per avere la riga, con i trattini alle altre.
    texts = await card(
      _member(playStyle: 'Regista')
          .copyWith(futStats: FutStats.empty.withValue(FutStat.tiro, 80)),
    );
    expect(texts, contains('80'));
    expect(texts.where((t) => t == '–'), hasLength(5));
    expect(texts, isNot(contains('REGISTA')));
  });

  testWidgets(
    'Completa la carta: dal profilo si apre il foglio, il primo tocco '
    'su + parte dall\'overall',
    (tester) async {
      final container = await startAppAt(tester, todayAt(17));
      await goToSection(tester, 'La mia carta');
      await tester.ensureVisible(find.text('Completa la carta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Completa la carta'));
      await tester.pumpAndSettle();

      String speed() => tester
          .widget<TextField>(find.byKey(const ValueKey('statistica-pac')))
          .controller!
          .text;
      expect(speed(), isEmpty);
      await tester.ensureVisible(find.byTooltip('Velocità, uno in più'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Velocità, uno in più'));
      await tester.pumpAndSettle();
      expect(speed(), '82');
      await tester.tap(find.byTooltip('Velocità, uno in più'));
      await tester.tap(find.byTooltip('Velocità, uno in più'));
      await tester.tap(find.byTooltip('Velocità, uno in meno'));
      await tester.pumpAndSettle();
      expect(speed(), '83');

      // Si esce solo confermando: quello che si è scritto non si perde per sbaglio.
      await tester.tap(find.byTooltip('Chiudi'));
      await tester.pumpAndSettle();
      expect(find.text('Uscire senza salvare?'), findsOneWidget);
      await tester.tap(find.text('Continua a scrivere'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Salva la carta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salva la carta'));
      await tester.pumpAndSettle();
      final me = container
          .read(rosaProvider)
          .value!
          .firstWhere((m) => m.id == 'demo');
      expect(me.futStats[FutStat.velocita], 83);
      // Fatto: l'invito sparisce.
      expect(find.text('Completa la carta'), findsNothing);
    },
  );

  testWidgets('La carta di un compagno non invita a completarla', (
    tester,
  ) async {
    await startAppAt(tester, todayAt(17));
    await goToSection(tester, 'Rosa completa');
    await tester.tap(find.text('MARCO ROSSI'));
    await tester.pumpAndSettle();
    expect(find.text('CARTA GIOCATORE'), findsOneWidget);
    expect(find.text('Completa la carta'), findsNothing);
  });

  testWidgets('"Tocca la carta per girarla" si legge solo le prime tre volte', (
    tester,
  ) async {
    await startAppAt(tester, todayAt(17));
    await goToSection(tester, 'Rosa completa');
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('MARCO ROSSI'));
      await tester.pumpAndSettle();
      expect(
        find.text('Tocca la carta per girarla'),
        i < 3 ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.byType(BackButton).last);
      await tester.pumpAndSettle();
    }
  });

  test('Trofei con il club: solo quelli della squadra, vinti da quando si è '
      'entrati', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    Future<List<String>> since(DateTime joined) async {
      final list = container.listen(trophiesSinceProvider(joined), (_, _) {});
      addTearDown(list.close);
      return [
        for (final t in await container.read(
          trophiesSinceProvider(joined).future,
        ))
          t.name,
      ];
    }

    // Senza i premi individuali (Miglior attacco, MVP di Rossi).
    expect(await since(DateTime(2025)), [
      'Coppa FVPA',
      'Campioni FVPA Serie C',
      'Torneo di Natale',
    ]);
    expect(await since(DateTime(2026, 4)), ['Coppa FVPA']);
    expect(await since(DateTime(2026, 7)), isEmpty);
  });
}
