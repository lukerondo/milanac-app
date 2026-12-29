import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:milanac/core/auth/auth_repository.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/auth/apple_button.dart';
import 'package:milanac/features/auth/login_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthClientOptions,
        AuthException,
        AuthFlowType,
        Session,
        SupabaseClient,
        User;

/// La pagina di accesso come la vede chi revisiona l'app per l'App Store.
void main() {
  Future<StreamController<Session?>> open(
    WidgetTester tester, {
    Brightness theme = Brightness.dark,
    Future<Set<LoginMethod>> Function()? methods,
  }) async {
    // iPhone SE: lo schermo più basso ancora in vendita.
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sessions = StreamController<Session?>();
    addTearDown(sessions.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith((ref) => sessions.stream),
          if (methods != null)
            loginMethodsProvider.overrideWith((ref) => methods()),
        ],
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

  testWidgets(
    'solo gli accessi accesi sul server: gli altri porterebbero a un errore',
    (tester) async {
      await open(tester, methods: () async => {LoginMethod.google});
      expect(outlined('Continua con Google'), findsOneWidget);
      expect(find.byType(AppleButton), findsNothing);
      expect(outlined('Microsoft'), findsNothing);
      expect(outlined('Yahoo'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('un solo accesso in più prende tutta la riga', (tester) async {
    await open(
      tester,
      methods: () async => {LoginMethod.google, LoginMethod.microsoft},
    );
    expect(
      tester.getSize(outlined('Microsoft')).width,
      tester.getSize(outlined('Continua con Google')).width,
    );
  });

  testWidgets('nessun accesso social: restano email e password', (
    tester,
  ) async {
    await open(tester, methods: () async => {});
    expect(find.text('oppure'), findsNothing);
    expect(find.text('Accedi'), findsOneWidget);
  });

  testWidgets('il server non risponde ancora: c\'è Google', (tester) async {
    await open(tester, methods: () => Completer<Set<LoginMethod>>().future);
    expect(outlined('Continua con Google'), findsOneWidget);
    expect(find.byType(AppleButton), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  test('gli accessi accesi, dalla risposta di Supabase', () {
    expect(
      loginMethodsOf({
        'external': {'google': true, 'apple': false, 'azure': false},
      }),
      {LoginMethod.google},
    );
    expect(
      loginMethodsOf({
        'external': {'google': true, 'apple': true, 'azure': true},
      }, yahoo: true),
      LoginMethod.values.toSet(),
    );
    expect(loginMethodsOf(null), isEmpty);
    expect(loginMethodsOf({'external': 'no'}), isEmpty);
  });

  test('email non partita: si dice che cosa fare', () {
    for (final message in [
      'Email address "a@b.it" cannot be used as it is not authorized',
      'Error sending confirmation email',
    ]) {
      expect(
        friendlyAuthError(AuthException(message)),
        contains('avvisa il Direttivo'),
      );
    }
  });

  testWidgets(
    'Android e Mac: niente pulsante di Apple',
    (tester) async {
      await open(tester);
      expect(find.byType(AppleButton), findsNothing);
      expect(outlined('Continua con Google'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  group('Continua con Apple', () {
    /// L'accesso con un pannello di Apple finto, che risponde [answer] o sbaglia con il
    /// codice [error]. Dice che cosa ha chiesto l'app al pannello e al server.
    Future<(SupabaseAuthRepository, Map?, Map?)> signIn({
      Map<String, String?>? answer,
      String? error,
    }) async {
      final messenger =
          TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      const channel = MethodChannel(
        'com.aboutyou.dart_packages.sign_in_with_apple',
      );
      Map? asked, sent;
      messenger.setMockMethodCallHandler(channel, (call) async {
        asked = (call.arguments as List).single as Map;
        if (error != null) throw PlatformException(code: error);
        return {'type': 'appleid', ...?answer};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      String part(Map<String, Object> m) =>
          base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
      final client = SupabaseClient(
        'http://server',
        'chiave',
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
          autoRefreshToken: false,
        ),
        httpClient: MockClient((request) async {
          expect(request.url.toString(), contains('grant_type=id_token'));
          sent = jsonDecode(request.body) as Map;
          return http.Response(
            jsonEncode({
              'access_token':
                  '${part({'alg': 'HS256'})}.${part({'exp': 4102444800})}.x',
              'token_type': 'bearer',
              'expires_in': 3600,
              'refresh_token': 'r',
              'user': {
                'id': 'n1',
                'aud': 'authenticated',
                'app_metadata': {'provider': 'apple'},
                'user_metadata': <String, Object>{},
                'created_at': '2026-12-29T10:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = SupabaseAuthRepository(client);
      await repo.signIn(LoginMethod.apple);
      return (repo, asked, sent);
    }

    test(
      'il pannello riceve l\'impronta del codice, il server il codice; il nome '
      'resta per la registrazione',
      () async {
        final (repo, asked, sent) = await signIn(
          answer: {
            'identityToken': 'gettone',
            'authorizationCode': 'c',
            'givenName': 'Mario',
            'familyName': 'De Rossi',
          },
        );
        expect(asked!['scopes'], ['email', 'fullName']);
        expect(sent!['provider'], 'apple');
        expect(sent['id_token'], 'gettone');
        expect(
          asked['nonce'],
          sha256.convert(utf8.encode(sent['nonce'] as String)).toString(),
        );
        expect(repo.appleName, (first: 'Mario', last: 'De Rossi'));
      },
    );

    test('dal secondo accesso Apple non dice più il nome', () async {
      final (repo, _, sent) = await signIn(
        answer: {'identityToken': 'gettone', 'authorizationCode': 'c'},
      );
      expect(sent, isNotNull);
      expect(repo.appleName, isNull);
    });

    test('pannello chiuso: niente errore e niente richiesta', () async {
      final (_, asked, sent) = await signIn(
        error: 'authorization-error/canceled',
      );
      expect((asked != null, sent), (true, null));
    });

    test('iPhone senza account Apple: si dice dove guardare', () async {
      await expectLater(
        signIn(error: 'authorization-error/unknown'),
        throwsA(
          isA<AuthException>().having(
            friendlyAuthError,
            'testo',
            contains('Impostazioni dell\'iPhone'),
          ),
        ),
      );
    });
  });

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
