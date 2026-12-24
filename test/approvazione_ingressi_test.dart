import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/auth/signup_gate.dart';
import 'package:milanac/core/errors.dart';
import 'package:milanac/core/teams.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/auth/gate_ui.dart';
import 'package:milanac/features/auth/pending_page.dart';
import 'package:milanac/features/direttivo/direttivo_page.dart';
import 'package:milanac/features/direttivo/entry_requests.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';
import 'package:milanac/features/walkout/celebrations.dart';

import 'helpers.dart';

/// Ha accettato il regolamento e aspetta il Direttivo.
final _richiesta = Member(
  id: 'n1',
  displayName: 'NUOVO',
  firstName: 'Nino',
  lastName: 'Nuovo',
  role: ClubRole.pending,
  joinedAt: DateTime(2026, 12, 1),
  teams: const {Team.futuro},
  fieldPosition: 'DC',
  entryRequested: true,
);

/// Chiede il Direttivo: conosceva tutte e due le password, ma aspetta lo stesso.
final _versoDirettivo = Member(
  id: 'n3',
  displayName: 'CAPO',
  firstName: 'Carlo',
  lastName: 'Capo',
  role: ClubRole.pending,
  requestedRole: ClubRole.direttivo,
  direttivoRoles: const [DirettivoRole.presidente],
  joinedAt: DateTime(2026, 12, 1),
  teams: const {Team.milanac, Team.futuro},
  fieldPosition: 'CC',
  entryRequested: true,
);

/// Registrazione lasciata a metà: niente da accettare.
final _incompleto = Member(
  id: 'n2',
  displayName: 'META',
  role: ClubRole.pending,
  joinedAt: DateTime(2026, 12, 2),
  registrationCompleted: false,
);

const _attesa = Profile(
  id: 'n1',
  displayName: 'NUOVO',
  role: ClubRole.pending,
  registrationCompleted: true,
  rulesAcceptedVersion: 2,
  entryRequested: true,
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('il dettaglio della richiesta: nome vero, squadra e ruolo', () {
    expect(joinRequestDetail(_richiesta), 'Nino Nuovo · MILANAC FUTURO · DC');
    expect(
      joinRequestDetail(_richiesta.copyWith(role: ClubRole.pending)),
      'Nino Nuovo · MILANAC FUTURO · DC',
    );
  });

  test('demo fedele: accetta solo il Direttivo, solo chi ha chiesto', () async {
    Profile? viewer = const Profile(
      id: 'p',
      displayName: 'Giocatore',
      role: ClubRole.giocatore,
    );
    final repo = DemoRosaRepository(
      viewer: () => viewer,
      extraMembers: [_richiesta, _incompleto],
    );
    await expectLater(repo.approve('n1'), throwsA(isA<AppError>()));
    viewer = Profile.demo;
    await expectLater(repo.approve('n2'), throwsA(isA<AppError>()));
    await repo.approve('n1');
    // Due del Direttivo nello stesso momento: il secondo non fa niente.
    await repo.approve('n1');
    final rosa = await repo.watchAll().first;
    expect(rosa.firstWhere((m) => m.id == 'n1').role, ClubRole.giocatore);
    expect(rosa.firstWhere((m) => m.id == 'n2').role, ClubRole.pending);
  });

  testWidgets('Rosa e squadre: la richiesta in cima, accettata con conferma', (
    tester,
  ) async {
    // Un telefono stretto: le due risposte devono stare nella riga.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = DemoRosaRepository(
      viewer: () => Profile.demo,
      extraMembers: [_incompleto, _richiesta],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [rosaRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: const RosaManagementPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('RICHIESTA D\'INGRESSO'), findsOneWidget);
    expect(find.text('Nino Nuovo · MILANAC FUTURO · DC'), findsOneWidget);
    expect(find.text('Registrazione non completata'), findsOneWidget);
    // Prima chi ha chiesto di entrare, poi chi non ha finito.
    expect(
      tester.getTopLeft(find.text('NUOVO')).dy,
      lessThan(tester.getTopLeft(find.text('META')).dy),
    );

    expect(find.text('Rifiuta'), findsOneWidget);
    await tester.tap(find.text('Accetta'));
    await tester.pumpAndSettle();
    expect(find.text('Accettare NUOVO?'), findsOneWidget);
    await tester.tap(find.text('Accetta').last);
    await tester.pumpAndSettle();
    expect(find.text('NUOVO è entrato nel club.'), findsOneWidget);
    final rosa = await repo.watchAll().first;
    expect(rosa.firstWhere((m) => m.id == 'n1').role, ClubRole.giocatore);
    expect(find.text('RICHIESTA D\'INGRESSO'), findsNothing);
    expect(find.text('IN ATTESA DI ENTRARE'), findsOneWidget);
  });

  test(
    'demo fedele: accettato come giocatore, niente ruoli del Direttivo',
    () async {
      final repo = DemoRosaRepository(
        viewer: () => Profile.demo,
        extraMembers: [_versoDirettivo],
      );
      await repo.approveAsPlayer('n3', Team.futuro);
      final m = (await repo.watchAll().first).firstWhere((m) => m.id == 'n3');
      expect(m.role, ClubRole.giocatore);
      expect(m.teams, {Team.futuro});
      expect(m.direttivoRoles, isEmpty);
      // Un altro del Direttivo l'ha appena accettato nel Direttivo: non si toglie così.
      final late = DemoRosaRepository(
        viewer: () => Profile.demo,
        extraMembers: [_versoDirettivo],
      );
      await late.approve('n3');
      await expectLater(
        late.approveAsPlayer('n3', Team.milanac),
        throwsA(isA<AppError>()),
      );
    },
  );

  /// Rosa e squadre su un telefono stretto, con la richiesta di [_versoDirettivo].
  Future<DemoRosaRepository> openRequest(WidgetTester tester) async {
    tester.view.physicalSize = const Size(960, 2080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = DemoRosaRepository(
      viewer: () => Profile.demo,
      extraMembers: [_versoDirettivo],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [rosaRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: const RosaManagementPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Che cosa potrà fare si legge già nella richiesta.
    expect(find.textContaining('chiede il Direttivo'), findsOneWidget);
    expect(find.textContaining(direttivoPowers), findsOneWidget);
    await tapVisible(tester, find.text('Accetta'));
    await tester.pumpAndSettle();
    expect(find.text('ACCETTARE CAPO?'), findsOneWidget);
    expect(find.textContaining(direttivoPowers), findsNWidgets(2));
    return repo;
  }

  testWidgets('chi chiede il Direttivo si accetta nel Direttivo', (
    tester,
  ) async {
    final repo = await openRequest(tester);
    await tapVisible(tester, find.text('Accetta nel Direttivo'));
    await tester.pumpAndSettle();
    final m = (await repo.watchAll().first).firstWhere((m) => m.id == 'n3');
    expect(m.role, ClubRole.direttivo);
    expect(m.teams, {Team.milanac, Team.futuro});
  });

  testWidgets(
    'chi chiede il Direttivo si accetta come giocatore di una squadra',
    (tester) async {
      final repo = await openRequest(tester);
      final futuro = find.widgetWithText(ChoicePill, 'MILANAC FUTURO');
      await tapVisible(tester, futuro);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Accetta come giocatore'));
      await tester.pumpAndSettle();
      expect(find.text('CAPO è entrato nel club.'), findsOneWidget);
      final m = (await repo.watchAll().first).firstWhere((m) => m.id == 'n3');
      expect(m.role, ClubRole.giocatore);
      expect(m.teams, {Team.futuro});
    },
  );

  testWidgets('dopo averlo accettato, "Avvisalo" apre la condivisione', (
    tester,
  ) async {
    String? shared;
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      shared = (call.arguments as Map)['text'] as String?;
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await openRequest(tester);
    await tapVisible(tester, find.text('Accetta come giocatore'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avvisalo'));
    await tester.pumpAndSettle();
    expect(shared, startsWith('Ciao Carlo, sei nel club!'));
    expect(shared, welcomeShareText(_versoDirettivo));
  });

  testWidgets('pagina d\'attesa: richiesta inviata, poi accettato si entra', (
    tester,
  ) async {
    final profiles = StreamController<Profile?>();
    addTearDown(profiles.close);
    final container = ProviderContainer(
      overrides: [profileProvider.overrideWith((ref) => profiles.stream)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: const PendingPage(),
        ),
      ),
    );
    profiles.add(_attesa);
    await tester.pumpAndSettle();
    expect(find.textContaining('Richiesta inviata'), findsOneWidget);
    expect(find.textContaining('rimosso o sospeso'), findsNothing);
    expect(container.read(entranceProvider), isFalse);

    // Il Direttivo lo accetta: parte l'ingresso con il walkout.
    profiles.add(
      const Profile(
        id: 'n1',
        displayName: 'NUOVO',
        role: ClubRole.giocatore,
        registrationCompleted: true,
        rulesAcceptedVersion: 2,
        entryRequested: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(entranceProvider), isTrue);
  });

  testWidgets('pagina d\'attesa: account sospeso resta il testo di prima', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileProvider.overrideWith(
            (ref) => Stream.value(
              const Profile(
                id: 's',
                displayName: 'Sospeso',
                role: ClubRole.giocatore,
                active: false,
              ),
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: const PendingPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('rimosso o sospeso'), findsOneWidget);
    expect(find.textContaining('Richiesta inviata'), findsNothing);
  });

  test('demo: l\'approvazione si accende e si spegne', () async {
    final gate = DemoSignupGateRepository();
    expect(await gate.approvalOn(), isTrue);
    await gate.setApproval(false);
    expect(await gate.approvalOn(), isFalse);
  });
}
