import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/features/home/home_page.dart';
import 'package:milanac/features/risultati/match.dart';
import 'package:milanac/features/risultati/media_viewer.dart';

import 'layout_pc_test.dart' show startApp;

/// I versi chiesti al telefono, dal primo all'ultimo ("liberi" = decide il telefono).
List<String> recordRotations(WidgetTester tester) {
  final asked = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemChrome.setPreferredOrientations') {
      final sides = call.arguments as List;
      asked.add(sides.isEmpty ? 'liberi' : sides.join(', '));
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return asked;
}

const upright = 'DeviceOrientation.portraitUp';

/// Una foto di un punto solo.
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets(
    'Telefono: l\'app resta in verticale, foto e clip si possono girare',
    (tester) async {
      final asked = recordRotations(tester);
      await startApp(tester, size: const Size(390, 844));
      expect(asked, [upright]);

      Navigator.of(
        tester.element(find.byType(HomePage)),
        rootNavigator: true,
      ).push(
        MaterialPageRoute<void>(
          builder: (_) => MediaGallery(
            items: [
              MatchMedia(
                id: 'f1',
                matchId: 'm1',
                type: MediaType.photo,
                localBytes: _pixel,
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(asked, [upright, 'liberi']);

      // Il telefono girato mentre si guarda la foto è sempre un telefono.
      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(asked, [upright, 'liberi']);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(asked, [upright, 'liberi', upright]);
    },
  );

  testWidgets('Tablet e PC girano liberi', (tester) async {
    final asked = recordRotations(tester);
    await startApp(tester, size: const Size(820, 1180));
    tester.view.physicalSize = const Size(1180, 820);
    await tester.pumpAndSettle();
    expect(asked, isEmpty);
  });

  testWidgets('Il testo grande del telefono vale fino al doppio', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    double seen() =>
        MediaQuery.textScalerOf(tester.element(find.byType(HomePage)))
            .scale(10);

    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    await startApp(tester, size: const Size(390, 844));
    expect(seen(), 18);
    tester.platformDispatcher.textScaleFactorTestValue = 3.1;
    await tester.pumpAndSettle();
    expect(seen(), 20);
  });
}
