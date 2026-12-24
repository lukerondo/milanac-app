import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:milanac/core/auth/auth_repository.dart';
import 'package:milanac/core/auth/terms.dart';
import 'package:milanac/core/clock.dart';
import 'package:milanac/core/router.dart';
import 'package:milanac/features/auth/terms_checkbox.dart';
import 'package:milanac/features/intro/intro_state.dart';
import 'package:milanac/features/registrazione/registration_repository.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';
import 'package:milanac/main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers.dart';
import 'labeled_field.dart';
import 'router_gates_test.dart' show gate;

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  // Un testo letto dal test di prima resterebbe legato al suo orologio finto: la pagina
  // girerebbe a vuoto sul caricamento.
  setUp(rootBundle.clear);

  Future<ProviderContainer> start(
    WidgetTester tester, {
    String? path,
    bool intro = true,
    bool alreadyAccepted = false,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 24, 12)),
        if (alreadyAccepted) termsAcceptedProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    if (intro) container.read(introDoneProvider.notifier).complete();
    if (path != null) container.read(routerProvider).go(path);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MilanacApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> clearToast(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  test('la versione mandata al server è la data scritta nei Termini', () {
    final text = File('assets/legal/termini.md').readAsStringSync();
    final date = DateFormat(
      'd MMMM y',
      'it',
    ).format(DateTime.parse(termsVersion));
    expect(text, contains('Ultimo aggiornamento: $date'));
  });

  test('i Termini dicono le cose che contano, con parole semplici', () {
    final text = File('assets/legal/termini.md').readAsStringSync();
    for (final words in [
      'club amatoriale',
      'Non abbiamo legami',
      'almeno $minimumAge anni',
      'Direttivo accetta la richiesta',
      'Niente insulti',
      'segnalarlo',
      'vengono tolti',
      'sospeso',
      'Elimina il mio account',
      '{{EMAIL}}',
    ]) {
      expect(text, contains(words), reason: words);
    }
    // La privacy non dice più che sotto i 14 anni si può entrare.
    final privacy = File('assets/legal/privacy.md').readAsStringSync();
    expect(privacy, contains('almeno $minimumAge anni'));
    expect(privacy, isNot(contains('consenso dei genitori')));
    expect(privacy, contains('Termini d\'uso'));
  });

  test('privacy e termini si leggono senza accesso', () {
    for (final path in ['/privacy', '/termini']) {
      expect(gate(path, session: const AsyncData(false)), isNull);
      expect(gate(path, profile: const AsyncData(null)), isNull);
      // E chi è dentro non viene rimandato alla Home.
      expect(gate(path), isNull);
    }
  });

  testWidgets('i Termini aperti dal loro indirizzo: niente intro, poi si va '
      'nell\'app', (tester) async {
    final container = await start(tester, path: '/termini', intro: false);
    expect(find.text('TERMINI D\'USO'), findsOneWidget);
    expect(find.textContaining('club amatoriale'), findsOneWidget);
    expect(find.textContaining('{{EMAIL}}'), findsNothing);
    container.read(introDoneProvider.notifier).complete();
    await tester.pumpAndSettle();
    expect(find.text('TERMINI D\'USO'), findsOneWidget);
    await tester.tap(find.byTooltip('Vai all\'app'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets(
    'Accesso: privacy e termini si aprono prima di avere un account',
    (tester) async {
      await start(tester, path: '/login');
      for (final (link, title) in [
        ('Privacy', 'Informativa sulla privacy'),
        ('Termini d\'uso', 'Chi può entrare'),
      ]) {
        await tester.ensureVisible(find.text(link));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.widgetWithText(TextButton, link)).height,
          greaterThanOrEqualTo(48),
        );
        await tester.tap(find.text(link));
        await tester.pumpAndSettle();
        expect(find.text(title), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('ACCEDI'), findsOneWidget);
      }
    },
  );

  testWidgets('Account con l\'email: senza la casella non si crea', (
    tester,
  ) async {
    await start(tester, path: '/login');
    await tester.ensureVisible(find.text('Registrati'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrati'));
    await tester.pumpAndSettle();
    await tester.enterText(labeledField('Email'), 'nuovo@example.com');
    await tester.enterText(
      labeledField('Password (almeno 8 caratteri)'),
      'milanac-2026',
    );
    await tester.ensureVisible(find.text('Crea il mio account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crea il mio account'));
    await tester.pump();
    expect(find.text(termsMissingText), findsOneWidget);
    expect(find.text('Controlla la tua email'), findsNothing);
    await clearToast(tester);

    await acceptTerms(tester);
    await tester.ensureVisible(find.text('Crea il mio account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crea il mio account'));
    await tester.pumpAndSettle();
    expect(find.text('Controlla la tua email'), findsOneWidget);
  });

  testWidgets('Registrazione: servono 14 anni e la casella dei Termini', (
    tester,
  ) async {
    await start(tester, path: '/registrazione');
    await tester.enterText(labeledField('Nome'), 'Mario');
    await tester.enterText(labeledField('Cognome'), 'Rossi');
    // 13 anni nel 2026, poi un anno che non esiste ancora.
    for (final (year, message) in [
      ('2013', tooYoungText),
      ('2027', 'Anno di nascita non valido.'),
    ]) {
      await tester.enterText(labeledField('Anno di nascita'), year);
      await tester.tap(find.text('Avanti'));
      await tester.pump();
      expect(find.text(message), findsOneWidget);
      await clearToast(tester);
    }
    await tester.enterText(labeledField('Anno di nascita'), '2012');
    await tester.tap(find.text('Avanti'));
    await tester.pump();
    expect(find.text(termsMissingText), findsOneWidget);
    expect(find.text('Passo 1 di 3'), findsOneWidget);
    await clearToast(tester);
    await acceptTerms(tester);
    await tester.tap(find.text('Avanti'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 2 di 3'), findsOneWidget);
  });

  testWidgets('chi li ha accettati creando l\'account non li ritrova', (
    tester,
  ) async {
    await start(tester, path: '/registrazione', alreadyAccepted: true);
    expect(find.byType(TermsCheckbox), findsNothing);
    await tester.enterText(labeledField('Nome'), 'Mario');
    await tester.enterText(labeledField('Cognome'), 'Rossi');
    await tester.enterText(labeledField('Anno di nascita'), '1995');
    await tester.tap(find.text('Avanti'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 2 di 3'), findsOneWidget);
  });

  testWidgets('Impostazioni: i 14 anni contano solo se si cambia l\'anno', (
    tester,
  ) async {
    final container = await start(tester);
    final rosa = container.read(rosaRepositoryProvider) as DemoRosaRepository;
    final me = (await rosa.watchAll().first).firstWhere((m) => m.id == 'demo');
    // Dentro da prima della regola, con dodici anni.
    await rosa.saveProfile(
      me.withPersonalData(
        displayName: me.displayName,
        gamertag: me.gamertag,
        birthDate: null,
        city: null,
        nationality: null,
        preferredFoot: null,
        firstName: me.firstName,
        lastName: me.lastName,
        birthYear: 2014,
        motto: me.motto,
      ),
    );
    await goToSection(tester, 'Impostazioni');
    expect(find.text('Termini d\'uso', skipOffstage: false), findsOneWidget);
    // Tutta la pagina in vista: qui conta che cosa si salva.
    tester.view.physicalSize = const Size(1080, 4500);
    await tester.pumpAndSettle();
    Future<void> save() async {
      await tester.tap(find.text('Salva i dati'));
      await tester.pump();
    }

    await tester.tap(find.text('Dati personali'));
    await tester.pumpAndSettle();
    final year = labeledField('Anno di nascita');
    await tester.enterText(year, '2013');
    await save();
    expect(
      find.text('Per stare nel club servono almeno $minimumAge anni.'),
      findsOneWidget,
    );
    await clearToast(tester);
    await tester.enterText(year, '2014');
    await save();
    await tester.pumpAndSettle();
    expect(find.text('Dati salvati.'), findsOneWidget);
    await clearToast(tester);
  });

  test(
    'la versione dei Termini viaggia con l\'account e con la registrazione',
    () async {
      // Un server finto: registra il corpo della richiesta di iscrizione. (I test dei widget
      // bloccano la rete: qui si parla con questo computer.)
      HttpOverrides.global = null;
      Map<String, dynamic>? body;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        body = jsonDecode(
          await utf8.decodeStream(request),
        ) as Map<String, dynamic>;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'id': 'u1',
            'aud': 'authenticated',
            'created_at': '2026-12-24T10:00:00Z',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'identities': <Object>[],
          }),
        );
        await request.response.close();
      });
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'chiave',
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
      );
      addTearDown(client.dispose);
      await SupabaseAuthRepository(client)
          .signUpWithEmail('a@b.it', 'password-1');
      expect((body!['data'] as Map)['terms_version'], termsVersion);

      const data = RegistrationData(
        firstName: 'Mario',
        lastName: 'Rossi',
        birthYear: 1995,
        cardName: 'ROSSI',
        motto: null,
        teams: {},
        direttivo: false,
        direttivoPassword: null,
        direttivoRoles: [],
        fieldPosition: 'ATT',
        shirtNumber: null,
        platform: null,
      );
      expect(data.toParams()['p_terms_version'], termsVersion);
    },
  );
}
