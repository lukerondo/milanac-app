import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/auth/apple_button.dart';
import 'package:milanac/features/auth/login_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session, User;

/// La pagina di accesso come la vede chi revisiona l'app per l'App Store.
void main() {
  Future<StreamController<Session?>> open(
    WidgetTester tester, {
    Brightness theme = Brightness.dark,
  }) async {
    // iPhone SE: lo schermo più basso ancora in vendita.
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sessions = StreamController<Session?>();
    addTearDown(sessions.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sessionProvider.overrideWith((ref) => sessions.stream)],
        child: MaterialApp(theme: buildTheme(theme), home: const LoginPage()),
      ),
    );
    sessions.add(null);
    await tester.pumpAndSettle();
    return sessions;
  }

  Finder outlined(String label) =>
      find.widgetWithText(OutlinedButton, label, skipOffstage: false);

  testWidgets(
    'iPhone: Apple è largo quanto Google, sta sopra e si vede senza scorrere',
    (tester) async {
      await open(tester);
      final apple = tester.getRect(find.byType(AppleButton));
      final google = tester.getRect(outlined('Continua con Google'));
      expect(find.text('Continua con Apple'), findsOneWidget);
      expect(apple.width, google.width);
      expect(apple.height, greaterThanOrEqualTo(google.height));
      expect(apple.bottom, lessThan(google.top));
      expect(google.bottom, lessThan(667));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  for (final (theme, back) in [
    (Brightness.dark, Colors.white),
    (Brightness.light, Colors.black),
  ]) {
    testWidgets('Apple ammette solo bianco e nero: tema ${theme.name}', (
      tester,
    ) async {
      await open(tester, theme: theme);
      final button = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AppleButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(button.color, back);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  testWidgets('Android: niente pulsante di Apple', (tester) async {
    await open(tester);
    expect(find.byType(AppleButton), findsNothing);
    expect(outlined('Continua con Google'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'a fine accesso il foglio di Safari si chiude, solo su iPhone',
    (tester) async {
      final calls = <String>[];
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final sessions = await open(tester);
      expect(calls, isEmpty);
      sessions.add(
        Session(
          accessToken: 'prova',
          tokenType: 'bearer',
          user: const User(
            id: 'n1',
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-12-24T10:00:00Z',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        calls,
        defaultTargetPlatform == TargetPlatform.iOS ? ['closeWebView'] : [],
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}
