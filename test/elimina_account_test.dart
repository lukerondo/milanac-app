import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/auth_repository.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/local_flags.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/auth/delete_account.dart';
import 'package:milanac/features/auth/entry_request.dart';
import 'package:milanac/features/auth/pending_page.dart';
import 'package:milanac/features/impostazioni/impostazioni_page.dart';
import 'package:milanac/features/registrazione/registration_page.dart';
import 'package:milanac/features/regolamento/rules_accept_page.dart';

import 'helpers.dart';

class _FakeAuth extends DemoAuthRepository {
  bool online = true;
  var deleted = 0;

  @override
  Future<void> deleteAccount() async {
    if (!online) throw Exception('SocketException: rete assente');
    deleted++;
  }
}

const _attesa = Profile(
  id: 'n1',
  displayName: 'NUOVO',
  role: ClubRole.pending,
  registrationCompleted: true,
  rulesAcceptedVersion: 1,
  entryRequested: true,
);

const _sospeso = Profile(
  id: 's',
  displayName: 'Sospeso',
  role: ClubRole.giocatore,
  registrationCompleted: true,
  active: false,
);

const _aMeta = Profile(id: 'm', displayName: 'Meta', role: ClubRole.pending);

/// I negozi vogliono che l'account si possa eliminare da qualunque punto dell'app in cui ci
/// si può trovare, anche prima di essere accettati.
void main() {
  setUpAll(() => initializeDateFormatting('it'));

  late _FakeAuth auth;
  late MemoryFlags flags;
  setUp(() {
    auth = _FakeAuth();
    flags = MemoryFlags();
  });

  Future<void> open(WidgetTester tester, Widget page, Profile profile) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hasAccountProvider.overrideWithValue(true),
          profileProvider.overrideWith((ref) => Stream.value(profile)),
          authRepositoryProvider.overrideWithValue(auth),
          localFlagsProvider.overrideWithValue(flags),
        ],
        child: MaterialApp(theme: buildTheme(Brightness.dark), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  final delete = find.text('Elimina il mio account');

  Future<void> confirm(WidgetTester tester) async {
    await tester.pumpAndSettle();
    expect(find.text('Eliminare il tuo account?'), findsOneWidget);
    expect(find.text(deleteAccountText), findsOneWidget);
    expect(auth.deleted, 0);
    await tester.tap(find.widgetWithText(FilledButton, 'Elimina'));
    await tester.pumpAndSettle();
  }

  for (final (where, page, profile) in [
    ('in attesa del Direttivo', const PendingPage(), _attesa),
    ('da sospeso', const PendingPage(), _sospeso),
    ('iscrizione a metà', const RegistrationPage(), _aMeta),
    ('dalle Impostazioni', const ImpostazioniPage(), Profile.demo),
  ]) {
    testWidgets('$where: ci si può eliminare, dopo una conferma', (
      tester,
    ) async {
      await flags.setString(EntryRequest.key, 'n1');
      await open(tester, page, profile);
      // L'elenco della pagina (nella registrazione sta dentro ai passi).
      final step = find.byKey(const ValueKey('step-1'));
      await tester.scrollUntilVisible(
        delete,
        200,
        scrollable: find
            .descendant(
              of: step.evaluate().isEmpty ? find.byType(Scaffold) : step,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tapVisible(tester, delete);
      await confirm(tester);
      expect(auth.deleted, 1);
      expect(find.byType(AlertDialog), findsNothing);
      // Se n'è andato da sé: nessuno gli parlerà di una richiesta rifiutata.
      expect(await flags.getString(EntryRequest.key), isEmpty);
    });
  }

  testWidgets('dal regolamento da accettare: nel menu in alto', (tester) async {
    await open(tester, const RulesAcceptPage(), _aMeta);
    await tester.tap(find.byTooltip('Il tuo account'));
    await tester.pumpAndSettle();
    expect(find.text('Esci dall\'account'), findsOneWidget);
    await tester.tap(delete);
    await confirm(tester);
    expect(auth.deleted, 1);
  });

  testWidgets('se non riesce lo si legge lì, e si può riprovare', (
    tester,
  ) async {
    await open(tester, const PendingPage(), _attesa);
    await tapVisible(tester, delete);
    auth.online = false;
    await confirm(tester);
    expect(find.textContaining('connessione'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);

    auth.online = true;
    await tester.tap(find.widgetWithText(FilledButton, 'Elimina'));
    await tester.pumpAndSettle();
    expect(auth.deleted, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('"Annulla" non tocca niente', (tester) async {
    await open(tester, const PendingPage(), _attesa);
    await tapVisible(tester, delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(auth.deleted, 0);
    expect(find.textContaining('Richiesta inviata'), findsOneWidget);
  });
}
