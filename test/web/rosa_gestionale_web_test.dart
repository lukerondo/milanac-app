// La rosa per il gestionale dal browser: il file va nei Download, con il suo nome, e non nel
// pannello di condivisione del sistema (quello di Windows i .json li rifiuta). Gira solo in
// un browser: flutter test --platform chrome test/web
@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/clock.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';
import 'package:milanac/features/rosa/squad_export.dart';
import 'package:milanac/shared/member_photo.dart';

@JS('eval')
external JSAny? _eval(String code);

@JS('prova')
external _Prova get _prova;

extension type _Prova._(JSObject _) implements JSObject {
  /// I file scaricati: nome, inizio dell'indirizzo e tipo.
  external JSArray<JSString> get scaricati;

  /// Il contenuto dell'ultimo.
  external JSPromise<JSString> testo();

  /// Quante volte si è provato ad aprire il pannello di condivisione.
  external int get condivisi;
}

/// Un browser con il pannello di condivisione (come Chrome e Edge su Windows) che segna i
/// file scaricati invece di salvarli.
void _fakeBrowser() => _eval('''
  window.prova = { scaricati: [], condivisi: 0 };
  navigator.canShare = function () { return true; };
  navigator.share = async function () { prova.condivisi++; };
  document.onclick = function (e) {
    var a = e.target;
    if (a.tagName !== 'A') return;
    e.preventDefault();
    prova.scaricati.push(a.download + ' | ' + a.href.split(':')[0]);
    prova.testo = async function () { return (await fetch(a.href)).text(); };
  };
''');

List<String> _downloads() => [
  for (final d in _prova.scaricati.toDart) d.toDart,
];

void main() {
  setUp(_fakeBrowser);

  test('il file si scarica con il suo nome, senza condivisione', () async {
    // Qualche MB, come con le foto.
    final text = '{"nome":"Nicolò","foto":"${'A' * 3000000}"}';
    final delivered = await deliverSquadFile((
      bytes: utf8.encode(text),
      name: 'Rosa MILANAC 2026-12-29.json',
      players: 1,
      missingPhotos: 0,
    ));
    expect(delivered, isTrue);
    expect(_downloads(), ['Rosa MILANAC 2026-12-29.json | blob']);
    expect((await _prova.testo().toDart).toDart, text);
    expect(_prova.condivisi, 0);
  });

  testWidgets('dal menu, anche se intanto si cambia pagina', (tester) async {
    final photo = Completer<Uint8List?>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(
            () => DateTime.utc(2026, 12, 29, 20, 10),
          ),
          profileProvider.overrideWith((ref) => Stream.value(Profile.demo)),
          rosaRepositoryProvider.overrideWithValue(
            DemoRosaRepository(
              extraMembers: [
                Member(
                  id: 'aldo',
                  displayName: 'Aldo',
                  role: ClubRole.giocatore,
                  joinedAt: DateTime(2025),
                  avatarPath: 'aldo/foto_1.jpg',
                ),
              ],
            ),
          ),
          photoBytesProvider.overrideWith((ref, path) => photo.future),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(actions: const [SquadExportMenu()]),
                    ),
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
    await tester.tap(find.byTooltip('Altre azioni'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scarica la rosa per il gestionale'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Preparo la rosa'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Apri'), findsOneWidget);
    expect(_downloads(), isEmpty);

    photo.complete(null);
    await tester.pumpAndSettle();
    expect(_downloads(), ['Rosa MILANAC 2026-12-29.json | blob']);
    expect(_prova.condivisi, 0);
    expect(
      find.text('Rosa scaricata: 6 giocatori. Manca 1 foto: riprova tra poco.'),
      findsOneWidget,
    );
  });
}
