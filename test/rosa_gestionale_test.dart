import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/clock.dart';
import 'package:milanac/core/errors.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/carta/fut_stats.dart';
import 'package:milanac/features/carte/special_cards_repository.dart';
import 'package:milanac/features/direttivo/direttivo_page.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';
import 'package:milanac/features/rosa/squad_export.dart';
import 'package:milanac/shared/member_photo.dart';

import 'home_test.dart' show italyAt;

/// Il 29 dicembre 2026 alle 21:10 in Italia.
final _now = italyAt(2026, 12, 29, 21, 10);

final _png = img.encodePng(img.Image(width: 4, height: 5));
final _jpeg = img.encodeJpg(img.Image(width: 4, height: 5));

/// Solo l'intestazione di un WebP: per riconoscerlo basta.
final _webp = Uint8List.fromList([
  ...'RIFF'.codeUnits,
  ...[4, 0, 0, 0],
  ...'WEBP'.codeUnits,
]);

Member _member(
  String id, {
  String? name,
  String? position,
  ClubRole role = ClubRole.giocatore,
  bool active = true,
  FutStats stats = FutStats.empty,
  String? style,
  List<String> playStyles = const [],
  String? photo,
  String? cutout,
}) => Member(
  id: id,
  displayName: name ?? id,
  role: role,
  joinedAt: DateTime(2025),
  fieldPosition: position,
  active: active,
  futStats: stats,
  playStyle: style,
  playStyles: playStyles,
  avatarPath: photo,
  avatarCutoutPath: cutout,
);

SpecialCard _card(
  String player,
  CardSpecial kind, {
  required int daysAgo,
  int bonus = 5,
}) => SpecialCard(
  id: '$player-$daysAgo',
  playerId: player,
  kind: kind,
  reparto: 'ATT',
  bonus: bonus,
  startsAt: _now.subtract(Duration(days: daysAgo)),
  endsAt: _now.subtract(Duration(days: daysAgo - 7)),
);

/// I giocatori scritti nel file.
List<Map<String, dynamic>> _players(String json) =>
    ((jsonDecode(json) as Map)['giocatori'] as List).cast();

List<Map<String, dynamic>> _export(
  List<Member> rosa, {
  Iterable<SpecialCard> cards = const [],
  Map<String, Uint8List> photos = const {},
}) => _players(
  squadJson(
    rosa: rosa,
    specials: activeSpecialCards(cards, _now),
    photos: photos,
    now: _now,
  ),
);

/// I dati dell'app senza pagine: la rosa, le carte speciali e le foto di prova.
ProviderContainer _app({
  required List<Member> rosa,
  Stream<List<SpecialCard>>? cards,
  required Future<Uint8List?> Function(String path) photo,
  Duration? Function(int, Object) retry = retryForever,
}) {
  final container = ProviderContainer(
    retry: retry,
    overrides: [
      clockProvider.overrideWithValue(() => _now),
      rosaProvider.overrideWith((ref) => Stream.value(rosa)),
      specialCardsProvider.overrideWith(
        (ref) => cards ?? Stream.value(const []),
      ),
      photoBytesProvider.overrideWith((ref, path) => photo(path)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  group('Il file', () {
    test('formato: tutti i campi, nell\'ordine e su una riga sola', () {
      final rossi = Member(
        id: '1f3a9c2e-5b7d-4c1a-9e0f-2a6b8c4d7e11',
        displayName: 'Rossi',
        gamertag: 'Diavolo_9',
        role: ClubRole.giocatore,
        joinedAt: DateTime(2025),
        fieldPosition: 'ATT',
        shirtNumber: 9,
        teams: const {Team.futuro, Team.milanac},
        overall: 86,
        futStats: FutStats.fromJson(const {
          'phy': 78,
          'def': 40,
          'dri': 85,
          'pas': 74,
          'sho': 90,
          'pac': 88,
          'div': 12, // da portiere: non sulla sua carta
        }),
        nationality: 'IT',
        playStyle: 'finalizzatore',
        playStyles: const ['scatto', 'tiro_potente+', 'sconosciuto'],
        avatarPath: 'x/foto_1.jpg',
        avatarCutoutPath: 'x/ritaglio_1.webp',
      );
      expect(
        squadJson(
          rosa: [rossi],
          specials: {
            rossi.id: _card(rossi.id, CardSpecial.neroOro, daysAgo: 1),
          },
          photos: {'x/ritaglio_1.webp': _webp},
          now: _now,
        ),
        '{"tipo":"milanac-rosa","versione":1,"creata":"2026-12-29T21:10:00",'
        '"giocatori":[{"id":"1f3a9c2e","nome":"Rossi","gamertag":"Diavolo_9",'
        '"ruolo":"ATT","numero":9,"squadre":["milanac","futuro"],"overall":86,'
        '"speciale":"neroOro","bonus":5,"statistiche":{"VEL":88,"TIR":90,'
        '"PAS":74,"DRI":85,"DIF":40,"FIS":78},"nazionalita":"IT",'
        '"archetipo":"Finalizzatore",'
        '"playstyle":["Tiro potente+","Scatto bruciante"],'
        '"foto":"data:image/webp;base64,${base64Encode(_webp)}",'
        '"ritaglio":true}]}',
      );
    });

    test('chi non ha scelto niente: null, elenchi e statistiche vuoti', () {
      expect(_export([_member('p1')]).single, {
        'id': 'p1',
        'nome': 'p1',
        'gamertag': null,
        'ruolo': null,
        'numero': null,
        'squadre': ['milanac'],
        'overall': null,
        'speciale': null,
        'bonus': 0,
        'statistiche': <String, dynamic>{},
        'nazionalita': null,
        'archetipo': null,
        'playstyle': <dynamic>[],
        'foto': null,
        'ritaglio': false,
      });
    });

    test('giorno e ora in Italia, anche con l\'ora legale', () {
      final late = DateTime.utc(2026, 7, 1, 22, 30, 5);
      final json = squadJson(rosa: [], specials: {}, photos: {}, now: late);
      expect(
        json,
        '{"tipo":"milanac-rosa","versione":1,"creata":"2026-07-02T00:30:05",'
        '"giocatori":[]}',
      );
      expect(squadFileName(late), 'Rosa MILANAC 2026-07-02.json');
      expect(squadFileName(_now), 'Rosa MILANAC 2026-12-29.json');
    });

    test('per ruolo e poi per nome, senza ruolo in fondo; fuori chi aspetta '
        'di entrare e i rimossi', () {
      final players = _export([
        _member('a', name: 'Zeta', position: 'ATT'),
        _member('b', name: 'Senza ruolo'),
        _member('c', name: 'verdi', position: 'DC'),
        _member(
          'd',
          name: 'In attesa',
          position: 'POR',
          role: ClubRole.pending,
        ),
        _member('e', name: 'Bianchi', position: 'DC', role: ClubRole.direttivo),
        _member('f', name: 'Rimosso', position: 'POR', active: false),
        _member('g', name: 'Neri', position: 'POR'),
        _member('h', name: 'Libero', position: 'LIB'),
      ]);
      expect(players.map((p) => p['nome']), [
        'Neri',
        'Bianchi',
        'verdi',
        'Zeta',
        'Libero',
        'Senza ruolo',
      ]);
    });

    test('carta speciale: solo quella valida adesso, overall e statistiche '
        'restano quelli base', () {
      final stats = FutStats.fromJson(const {'pac': 97});
      Member player(String id) =>
          _member(id, position: 'ATT', stats: stats).copyWith(overall: 97);
      final players = _export(
        [player('blu'), player('mai'), player('oro'), player('scaduta')],
        cards: [
          _card('oro', CardSpecial.neroOro, daysAgo: 2, bonus: 3),
          _card('blu', CardSpecial.neroOro, daysAgo: 1),
          _card('blu', CardSpecial.blu, daysAgo: 6, bonus: 4),
          _card('scaduta', CardSpecial.neroOro, daysAgo: 7),
        ],
      );
      expect(
        [for (final p in players) (p['nome'], p['speciale'], p['bonus'])],
        [
          ('blu', 'blu', 4),
          ('mai', null, 0),
          ('oro', 'neroOro', 3),
          ('scaduta', null, 0),
        ],
      );
      for (final p in players) {
        expect(p['overall'], 97);
        expect(p['statistiche'], {'VEL': 97});
      }
    });

    test('statistiche del ruolo, nell\'ordine della carta e solo quelle che '
        'ci sono', () {
      final stats = FutStats.fromJson(const {
        'pos': 81,
        'spd': 50,
        'div': 84,
        'pac': 60,
        'phy': 70,
      });
      final players = _export([
        _member('portiere', position: 'POR', stats: stats),
        _member('senza ruolo', stats: stats),
      ]);
      expect((players[0]['statistiche'] as Map).entries.map((e) => '$e'), [
        'MapEntry(TUF: 84)',
        'MapEntry(VEL: 50)',
        'MapEntry(PIA: 81)',
      ]);
      expect(players[1]['statistiche'], {'VEL': 60, 'FIS': 70});
    });

    test('lo stile scritto a mano resta com\'è', () {
      expect(
        _export([_member('p1', style: 'Falso nueve')]).single['archetipo'],
        'Falso nueve',
      );
    });

    test('foto: senza sfondo se c\'è, altrimenti intera; il tipo si legge dai '
        'byte e non dal nome', () {
      final players = _export(
        [
          _member('a', photo: 'a/foto.jpg', cutout: 'a/ritaglio.webp'),
          _member('b', photo: 'b/foto.jpg', cutout: 'b/ritaglio.webp'),
          _member('c', photo: 'c/foto.jpg'),
          _member('d', photo: 'd/foto.jpg', cutout: 'd/ritaglio.webp'),
          _member('e', photo: 'e/foto.jpg'),
          _member('f'),
        ],
        photos: {
          'a/foto.jpg': _jpeg,
          'a/ritaglio.webp': _webp,
          'b/foto.jpg': _jpeg, // il ritaglio non è arrivato
          'c/foto.jpg': _png,
          'd/foto.jpg': _jpeg,
          'd/ritaglio.webp': Uint8List.fromList('<html>'.codeUnits),
          'e/foto.jpg': Uint8List(0),
        },
      );
      String url(String type, Uint8List bytes) =>
          'data:image/$type;base64,${base64Encode(bytes)}';
      expect(
        [for (final p in players) (p['nome'], p['foto'], p['ritaglio'])],
        [
          ('a', url('webp', _webp), true),
          ('b', url('jpeg', _jpeg), false),
          ('c', url('png', _png), false),
          ('d', url('jpeg', _jpeg), false),
          ('e', null, false),
          ('f', null, false),
        ],
      );
      expect(imageMime(Uint8List.fromList('RIFF1234WAVE'.codeUnits)), isNull);
    });

    test(
      'id corto, più lungo solo per chi altrimenti ne avrebbe uno uguale',
      () {
        final players = _export([
          _member('1f3a9c2e-5b7d-4c1a-9e0f-2a6b8c4d7e11', name: 'a'),
          _member('1f3a9c2e-5c00-4c1a-9e0f-2a6b8c4d7e11', name: 'b'),
          _member('77aa0b1c-5b7d-4c1a-9e0f-2a6b8c4d7e11', name: 'c'),
        ]);
        expect(players.map((p) => p['id']), [
          '1f3a9c2e-5b',
          '1f3a9c2e-5c',
          '77aa0b1c',
        ]);
      },
    );

    test('niente dati personali, anche quando il membro li ha', () {
      const id = '7b2f41d0-9c3e-4a55-8f17-c0de5afe1234';
      final json = squadJson(
        rosa: [
          Member(
            id: id,
            displayName: 'NOME SULLA CARTA',
            role: ClubRole.direttivo,
            joinedAt: DateTime(2019, 3, 17),
            firstName: 'Ermenegildo',
            lastName: 'Quattrocchi',
            birthYear: 1987,
            birthDate: DateTime(1987, 11, 23),
            city: 'Pinerolo',
            motto: 'Chi si ferma è perduto',
            direttivoRoles: const [DirettivoRole.presidente],
            preferredFoot: PreferredFoot.ambidestro,
            platform: GamePlatform.xbox,
            avatarUrl: 'https://esempio.it/e.quattrocchi@posta.it.png',
            avatarPath: '$id/foto_1700000000001.jpg',
            avatarCutoutPath: '$id/ritaglio_1700000000002.webp',
          ),
        ],
        specials: const {},
        photos: {'$id/foto_1700000000001.jpg': _jpeg},
        now: _now,
      ).toLowerCase();
      expect(json, contains('nome sulla carta'));
      for (final secret in [
        'ermenegildo',
        'quattrocchi',
        '1987',
        '11-23',
        'pinerolo',
        'perduto',
        'presidente',
        'direttivo',
        'ambidestro',
        'xbox',
        '2019',
        '@',
        'https',
        '7b2f41d0-',
        'c0de5afe1234',
        'foto_',
        'ritaglio_',
      ]) {
        expect(json, isNot(contains(secret)));
      }
    });

    test(
      'asterischi: spariscono dal testo e tornano uguali a chi lo legge',
      () {
        // Il testo finisce in un commento JavaScript: "*/" lo chiuderebbe.
        const tag = 'è\\* "**"\n/*';
        final json = squadJson(
          rosa: [_member('p1', name: 'A*/B').copyWith(gamertag: tag)],
          specials: const {},
          photos: const {},
          now: _now,
        );
        expect(json, isNot(contains('*')));
        expect(json, isNot(contains('\n')), reason: 'una riga sola');
        expect(json, contains(r'"nome":"A\u002a/B"'));
        final player = _players(json).single;
        expect(player['nome'], 'A*/B');
        expect(player['gamertag'], tag);
      },
    );
  });

  group('Raccolta delle foto', () {
    test('al massimo quattro alla volta, e arrivano tutte', () async {
      var now = 0, most = 0;
      final container = _app(
        rosa: [
          for (var i = 0; i < 15; i++) _member('p$i', cutout: 'p$i/ritaglio'),
        ],
        photo: (path) async {
          most = math.max(most, ++now);
          await Future<void>.delayed(const Duration(milliseconds: 5));
          now--;
          return _webp;
        },
      );
      final file = await buildSquadFile(container);
      expect(most, 4);
      expect((file.players, file.missingPhotos), (15, 0));
      final players = _players(utf8.decode(file.bytes));
      expect(players.map((p) => p['ritaglio']), everyElement(isTrue));
    });

    test(
      'la foto intera si scarica solo se quella senza sfondo non va',
      () async {
        final asked = <String>[];
        final container = _app(
          rosa: [
            _member('a', photo: 'a/foto', cutout: 'a/ritaglio'),
            _member('b', photo: 'b/foto', cutout: 'b/ritaglio'),
          ],
          photo: (path) async {
            asked.add(path);
            if (path == 'b/ritaglio') throw Exception('non c\'è');
            return path.endsWith('foto') ? _jpeg : _webp;
          },
        );
        final file = await buildSquadFile(container);
        expect(asked..sort(), ['a/ritaglio', 'b/foto', 'b/ritaglio']);
        expect(file.missingPhotos, 0);
        expect(_players(utf8.decode(file.bytes)).map((p) => p['ritaglio']), [
          true,
          false,
        ]);
      },
    );

    test('una che non arriva non blocca, anche se la pagina la sta riprovando '
        'da sola', () async {
      // L'avatar di una riga in vista: con i nuovi tentativi dell'app il suo
      // provider.future non finisce mai.
      final container = _app(
        rosa: [
          _member('a', photo: 'a/foto'),
          _member('b', photo: 'b/foto'),
          _member('c'),
        ],
        photo: (path) async =>
            path == 'a/foto' ? throw const AppError('giù') : _jpeg,
      );
      container.listen(photoBytesProvider('a/foto'), (_, _) {});
      final file = await buildSquadFile(container);
      expect((file.players, file.missingPhotos), (3, 1));
      expect(_players(utf8.decode(file.bytes)).map((p) => p['foto'] != null), [
        false,
        true,
        false,
      ]);
    });

    test('un errore di prima non conta: si riprova subito', () async {
      var online = false;
      final container = _app(
        rosa: [_member('a', photo: 'a/foto')],
        photo: (path) async => online ? _jpeg : throw Exception('senza rete'),
        // Il prossimo tentativo dell'app sarebbe tra un'ora.
        retry: (_, _) => const Duration(hours: 1),
      );
      final avatar = container.listen(photoBytesProvider('a/foto'), (_, _) {});
      await pumpEventQueue();
      expect(avatar.read().hasError, isTrue);
      online = true;
      expect((await buildSquadFile(container)).missingPhotos, 0);
    });

    test('le carte speciali si aspettano, e una data mentre si scaricano le '
        'foto c\'è già', () async {
      final cards = StreamController<List<SpecialCard>>();
      addTearDown(cards.close);
      final asked = <String>[];
      final photo = Completer<Uint8List>();
      final container = _app(
        rosa: [
          _member('a', photo: 'a/foto'),
          _member('b'),
        ],
        cards: cards.stream,
        photo: (path) {
          asked.add(path);
          return photo.future;
        },
      );
      final building = buildSquadFile(container);
      await pumpEventQueue();
      expect(asked, isEmpty, reason: 'prima le carte');
      cards.add([_card('a', CardSpecial.blu, daysAgo: 1)]);
      await pumpEventQueue();
      expect(asked, ['a/foto']);
      cards.add([
        _card('a', CardSpecial.blu, daysAgo: 1),
        _card('b', CardSpecial.neroOro, daysAgo: 0),
      ]);
      await pumpEventQueue();
      photo.complete(_jpeg);
      final json = utf8.decode((await building).bytes);
      expect(_players(json).map((p) => p['speciale']), ['blu', 'neroOro']);
    });
  });

  group('La voce in Rosa e squadre', () {
    final menu = find.byTooltip('Altre azioni');
    final working = find.byTooltip('Preparo la rosa');
    final item = find.text('Scarica la rosa per il gestionale');

    /// Le condivisioni chieste al telefono; [result] è la risposta del foglio.
    List<Map<dynamic, dynamic>> recordShares(
      WidgetTester tester, {
      String result = 'com.whatsapp',
    }) {
      final shares = <Map<dynamic, dynamic>>[];
      final folder = Directory.systemTemp.createTempSync('rosa_gestionale');
      final messenger = tester.binding.defaultBinaryMessenger;
      const share = MethodChannel('dev.fluttercommunity.plus/share');
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(share, (call) async {
        shares.add(call.arguments as Map);
        return result;
      });
      messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
      addTearDown(() {
        messenger.setMockMethodCallHandler(share, null);
        messenger.setMockMethodCallHandler(paths, null);
        folder.deleteSync(recursive: true);
      });
      return shares;
    }

    /// Apre la pagina con la rosa della demo (cinque giocatori) e i membri [extra].
    Future<void> openPage(
      WidgetTester tester, {
      List<Member> extra = const [],
      List<Override> overrides = const [],
      Profile viewer = Profile.demo,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: retryForever, // come in main.dart
          overrides: [
            clockProvider.overrideWithValue(() => _now),
            profileProvider.overrideWith((ref) => Stream.value(viewer)),
            rosaRepositoryProvider.overrideWithValue(
              DemoRosaRepository(viewer: () => viewer, extraMembers: extra),
            ),
            ...overrides,
          ],
          child: MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const RosaManagementPage(),
                    ),
                  ),
                  child: const Text('Apri'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Apri'));
      await tester.pumpAndSettle();
      expect(find.text('ROSA E SQUADRE'), findsOneWidget);
    }

    /// Lascia lavorare il telefono vero (il file si scrive davvero) finché [done].
    Future<void> waitFor(WidgetTester tester, bool Function() done) async {
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && !done(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();
    }

    testWidgets('chi non è del Direttivo non la vede', (tester) async {
      await openPage(
        tester,
        viewer: const Profile(
          id: 'p2',
          displayName: 'Marco Rossi',
          role: ClubRole.giocatore,
          registrationCompleted: true,
        ),
      );
      expect(menu, findsNothing);
      expect(working, findsNothing);
    });

    testWidgets('prepara il file una volta sola, lo passa al telefono con il '
        'suo nome e dice quante foto mancano', (tester) async {
      final shares = recordShares(tester);
      final photos = Completer<void>();
      await openPage(
        tester,
        extra: [
          _member('aldo', name: 'Aldo', photo: 'aldo/foto'),
          _member('bice', name: 'Bice', photo: 'bice/foto'),
        ],
        overrides: [
          photoBytesProvider.overrideWith((ref, path) async {
            await photos.future;
            // Quella di Bice non arriva: la sua riga, in vista, la richiede ancora.
            return path == 'bice/foto' ? throw Exception('senza rete') : _jpeg;
          }),
        ],
      );
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(
        find.text('Nomi, ruoli, carte e foto per il programma sulla chiavetta'),
        findsOneWidget,
      );
      final place = tester.getCenter(menu);
      await tester.runAsync(() async {
        await tester.tap(item);
        await tester.pump();
        await tester.tap(item, warnIfMissed: false);
        await tester.pump(const Duration(seconds: 1));
        // Al posto del menu gira il caricamento, e toccarlo non fa niente.
        expect(working, findsOneWidget);
        expect(menu, findsNothing);
        await tester.tapAt(place);
        await tester.pump(const Duration(seconds: 1));
        expect(item, findsNothing);
        expect(shares, isEmpty);
      });

      photos.complete();
      await waitFor(tester, () => menu.evaluate().isNotEmpty);
      expect(
        find.text(
          'Rosa condivisa: 7 giocatori. Manca 1 foto: riprova tra poco.',
        ),
        findsOneWidget,
      );
      expect(working, findsNothing);

      final share = shares.single;
      expect(share.keys, ['paths', 'mimeTypes'], reason: 'solo il file');
      expect(share['mimeTypes'], ['application/json']);
      final file = File((share['paths'] as List).single as String);
      expect(file.uri.pathSegments.last, 'Rosa MILANAC 2026-12-29.json');
      final bytes = file.readAsBytesSync();
      expect(bytes.first, '{'.codeUnitAt(0), reason: 'senza BOM');
      expect(bytes, isNot(contains('\n'.codeUnitAt(0))));
      final players = _players(utf8.decode(bytes));
      expect(players.map((p) => p['nome']), [
        'Andrea Neri',
        'Luca Bianchi',
        'Demo Direttivo',
        'Paolo Verdi',
        'Marco Rossi',
        'Aldo',
        'Bice',
      ]);
      expect(players.first['speciale'], 'blu');
      expect(players.map((p) => p['foto'] != null), [
        ...[false, false, false, false, false],
        ...[true, false],
      ]);
    });

    testWidgets('foglio di condivisione chiuso: nessun avviso', (tester) async {
      final shares = recordShares(tester, result: '');
      await openPage(tester);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(item));
      await waitFor(tester, () => shares.isNotEmpty);
      expect(shares, hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
      expect(menu, findsOneWidget);
    });

    testWidgets('pagina chiusa mentre prepara: non si apre niente', (
      tester,
    ) async {
      final shares = recordShares(tester);
      final photo = Completer<Uint8List>();
      await openPage(
        tester,
        extra: [_member('aldo', name: 'Aldo', photo: 'aldo/foto')],
        overrides: [
          photoBytesProvider.overrideWith((ref, path) => photo.future),
        ],
      );
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pump(const Duration(seconds: 1));
      expect(working, findsOneWidget);
      await tester.tap(find.byTooltip('Indietro'));
      await tester.pumpAndSettle();
      expect(find.text('Apri'), findsOneWidget);
      photo.complete(_jpeg);
      await waitFor(tester, () => shares.isNotEmpty);
      expect(shares, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('senza le carte speciali niente file: lo dice e si può '
        'riprovare', (tester) async {
      final shares = recordShares(tester);
      await openPage(
        tester,
        overrides: [
          specialCardsProvider.overrideWith(
            (ref) => Stream.error(Exception('giù')),
          ),
        ],
      );
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.text('Rosa non scaricata. Riprova.'), findsOneWidget);
      expect(menu, findsOneWidget);
      expect(shares, isEmpty);
    });
  });
}
