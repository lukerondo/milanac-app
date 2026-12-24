import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/features/albo_doro/trophies_repository.dart';
import 'package:milanac/features/albo_doro/trophy.dart';
import 'package:milanac/features/albo_doro/trophy_editor.dart';
import 'package:milanac/features/carte/assign_cards_sheet.dart';
import 'package:milanac/features/carte/special_cards_repository.dart';
import 'package:milanac/features/regolamento/rules_editor_page.dart';
import 'package:milanac/features/regolamento/rules_repository.dart';
import 'package:milanac/features/risultati/match.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/member_editor.dart';
import 'package:milanac/features/tattiche/tactics_repository.dart';
import 'package:milanac/features/tattiche/tattiche_page.dart';
import 'package:milanac/features/tornei/tornei_page.dart';
import 'package:milanac/features/tornei/tournaments_repository.dart';
import 'package:milanac/shared/editor_sheet.dart';
import 'package:milanac/shared/shared_links.dart';

import 'helpers.dart';
import 'home_test.dart' show startAppAt, todayInItalyAt;

/// Quanto è alta la barra di stato di un iPhone con la tacca.
const _notch = 59.0;

final _member = Member(
  id: 'p1',
  displayName: 'Marco Rossi',
  role: ClubRole.giocatore,
  joinedAt: DateTime(2025, 9),
);

/// Una pagina a schermo intero (niente barre dell'app) con un pulsante che esegue [open].
Future<void> pumpPage(
  WidgetTester tester,
  void Function(BuildContext context) open, {
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: _notch);
  tester.view.viewPadding = const FakeViewPadding(top: _notch);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => open(context),
                child: const Text('Apri'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  // Il campo dove si è appena scritto finisce prima di portarsi in vista.
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

/// L'errore si legge: è nel foglio, sullo schermo e sopra il pulsante [button].
void expectErrorInSheet(WidgetTester tester, String error, String button) {
  final text = find.descendant(
    of: find.byType(EditorSheet),
    matching: find.textContaining(error),
  );
  expect(text.hitTestable(), findsOneWidget);
  expect(
    tester.getRect(text).bottom,
    lessThanOrEqualTo(tester.getRect(find.text(button)).top),
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  final editors = <String, void Function(BuildContext)>{
    'NUOVO TORNEO': showTournamentEditor,
    'NUOVA TATTICA': showTacticEditor,
    'NUOVO TROFEO': showTrophyEditor,
    'MODIFICA MEMBRO': (context) => showMemberEditor(context, _member),
    'NUOVO LINK': (context) => showSharedLinkEditor(
      context,
      category: LinkCategory.musica,
      onSave: (_) async {},
    ),
  };
  for (final MapEntry(key: title, value: open) in editors.entries) {
    testWidgets('$title: titolo e X sotto l\'orologio del telefono; chiede '
        'prima di uscire solo se si è scritto qualcosa', (tester) async {
      await pumpPage(tester, open);
      await tapText(tester, 'Apri');
      expect(find.text(title), findsOneWidget);
      final close = find.byTooltip('Chiudi');
      expect(tester.getRect(close).top, greaterThanOrEqualTo(_notch));
      // Il pulsante per la foto è largo quanto quello per salvare.
      final save = tester.getRect(find.bySubtype<FilledButton>().last);
      final photo = find.bySubtype<OutlinedButton>();
      if (photo.evaluate().isNotEmpty) {
        final button = tester.getRect(photo);
        expect((button.left, button.right), (save.left, save.right));
      }
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byType(EditorSheet), findsNothing);

      await tapText(tester, 'Apri');
      await tester.enterText(find.byType(TextField).first, 'Scritto adesso');
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.text('Uscire senza salvare?'), findsOneWidget);
      await tapText(tester, 'Continua a scrivere');
      expect(find.text('Scritto adesso'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Esci');
      expect(find.byType(EditorSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Torneo aperto a schermo intero: gli errori si leggono nel foglio, '
    'che resta com\'era',
    (tester) async {
      await startAppAt(
        tester,
        todayInItalyAt(17),
        overrides: [
          tournamentsRepositoryProvider.overrideWithValue(
            _OfflineTournaments(),
          ),
        ],
      );
      await goToSection(tester, 'Tornei');
      await tester.tap(find.text('FVPA SERIE B'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Modifica torneo'));
      await tester.pumpAndSettle();
      final name = find.widgetWithText(TextField, 'Nome del torneo');
      await tester.enterText(name, '');
      await tapText(tester, 'Salva torneo');
      expectErrorInSheet(tester, 'Scrivi il nome del torneo.', 'Salva torneo');

      await tester.enterText(name, 'FVPA Serie A');
      await tapText(tester, 'Salva torneo');
      expectErrorInSheet(tester, 'Nessuna connessione', 'Salva torneo');
      expect(find.text('FVPA Serie A'), findsOneWidget);
    },
  );

  testWidgets('Torneo eliminato: si chiudono il foglio e la sua pagina', (
    tester,
  ) async {
    await startAppAt(tester, todayInItalyAt(17));
    await goToSection(tester, 'Tornei');
    await tester.tap(find.text('FVPA SERIE B'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Modifica torneo'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Elimina torneo');
    await tapText(tester, 'Elimina');
    expect(find.byType(EditorSheet), findsNothing);
    expect(find.byType(TournamentPage), findsNothing);
    expect(find.text('Nuovo torneo'), findsOneWidget);
    expect(find.text('FVPA SERIE B'), findsNothing);
  });

  testWidgets('Classifica: una squadra tolta si rimette con "Annulla"; con '
      'modifiche non salvate si chiede prima di uscire', (tester) async {
    final repo = DemoTournamentsRepository();
    const rows = [
      StandingRow(teamName: 'MILANAC', won: 2, isUs: true),
      StandingRow(teamName: 'Dinamo Pixel', won: 1, lost: 1),
    ];
    await pumpPage(
      tester,
      (context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              const StandingsEditorPage(tournamentId: 'tr1', initial: rows),
        ),
      ),
      overrides: [tournamentsRepositoryProvider.overrideWithValue(repo)],
    );
    final team = find.text('Dinamo Pixel');
    Future<void> back() async {
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }

    // Senza modifiche si esce subito.
    await tapText(tester, 'Apri');
    await back();
    expect(find.byType(StandingsEditorPage), findsNothing);

    // Senza nome la squadra non passa, e lo dice.
    await tapText(tester, 'Apri');
    await tapText(tester, 'Aggiungi squadra');
    await tapText(tester, 'Fatto');
    expectErrorInSheet(tester, 'Scrivi il nome della squadra.', 'Fatto');
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();

    // Tolta e rimessa: niente è cambiato.
    await tester.tap(team);
    await tester.pumpAndSettle();
    await tapText(tester, 'Togli dalla classifica');
    expect(team, findsNothing);
    await tapText(tester, 'Annulla');
    expect(team, findsOneWidget);
    await back();
    expect(find.byType(StandingsEditorPage), findsNothing);

    // Tolta, poi se ne corregge un'altra: "Annulla" rimette quella e basta.
    await tapText(tester, 'Apri');
    await tester.tap(team);
    await tester.pumpAndSettle();
    await tapText(tester, 'Togli dalla classifica');
    await tester.tap(find.text('MILANAC'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Vinte'), '5');
    await tapText(tester, 'Fatto');
    await tapText(tester, 'Annulla');
    expect(team, findsOneWidget);
    expect(find.text('15'), findsOneWidget);

    // Senza toccarlo, l'avviso se ne va da solo.
    await tester.tap(team);
    await tester.pumpAndSettle();
    await tapText(tester, 'Togli dalla classifica');
    expect(find.text('Annulla'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Annulla'), findsNothing);
    await back();
    await tapText(tester, 'Esci');
    expect(find.byType(StandingsEditorPage), findsNothing);

    // Una vittoria in più: si chiede, e dopo "SALVA" si esce senza domande.
    await tapText(tester, 'Apri');
    await tester.tap(team);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Vinte'), '3');
    await tapText(tester, 'Fatto');
    await back();
    expect(find.text('Uscire senza salvare?'), findsOneWidget);
    await tapText(tester, 'Continua a scrivere');
    await tapText(tester, 'SALVA');
    expect(find.byType(StandingsEditorPage), findsNothing);
    final saved = await repo.standings('tr1');
    expect(saved.firstWhere((r) => r.teamName == 'Dinamo Pixel').won, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Carte della partita: mentre si aspetta la rosa il foglio si può '
      'chiudere', (tester) async {
    await pumpPage(
      tester,
      (context) => showAssignCardsSheet(
        context,
        ClubMatch(
          id: 'm1',
          kind: MatchKind.torneo,
          opponent: 'Dinamo Pixel',
          playedAt: DateTime(2026, 10, 15, 21),
        ),
      ),
      overrides: [
        specialCardsProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    await tester.tap(find.text('Apri'));
    // Il caricamento gira all'infinito: niente pumpAndSettle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('CARTE SPECIALI DELLA PARTITA'), findsOneWidget);
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    expect(find.byType(EditorSheet), findsNothing);
  });

  testWidgets('Articolo del regolamento: se il salvataggio non riesce il testo '
      'resta nel foglio', (tester) async {
    final repo = _OfflineRules();
    await pumpPage(
      tester,
      (context) => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const RulesEditorPage())),
      overrides: [rulesRepositoryProvider.overrideWithValue(repo)],
    );
    await tapText(tester, 'Apri');
    await tapText(tester, 'Nuovo articolo');
    await tapText(tester, 'Salva');
    expectErrorInSheet(tester, 'Servono titolo e testo.', 'Salva');
    await tester.enterText(
      find.widgetWithText(TextField, 'Titolo'),
      'Art. 12 Puntualità',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Testo'),
      'Si entra in lobby alle 21:15.',
    );
    await tapText(tester, 'Salva');
    expectErrorInSheet(tester, 'Nessuna connessione', 'Salva');
    expect(find.text('Si entra in lobby alle 21:15.'), findsOneWidget);

    repo.offline = false;
    await tapText(tester, 'Salva');
    expect(find.byType(EditorSheet), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Art. 12 Puntualità'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
  });

  testWidgets('Trofeo che non si riesce a eliminare: il foglio si chiude e '
      'l\'avviso si legge sulla pagina', (tester) async {
    await pumpPage(
      tester,
      (context) => showTrophyDetails(
        context,
        const Trophy(id: 't1', seasonId: 's1', name: 'Coppa FVPA'),
        canEdit: true,
      ),
      overrides: [
        trophiesRepositoryProvider.overrideWithValue(_OfflineTrophies()),
      ],
    );
    await tapText(tester, 'Apri');
    await tapText(tester, 'Elimina');
    await tester.tap(find.widgetWithText(FilledButton, 'Elimina'));
    await tester.pumpAndSettle();
    expect(find.text('Coppa FVPA'), findsNothing);
    expect(
      find.textContaining('Nessuna connessione').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('Mentre si scrive, la barra delle schede è coperta: cambiando '
      'scheda per sbaglio si perderebbe tutto', (tester) async {
    await startAppAt(tester, todayInItalyAt(17));
    await goToPath(tester, '/tattiche');
    final bar = find.byType(NavigationBar);
    expect(bar.hitTestable(), findsOneWidget);
    await tapText(tester, 'Nuova tattica');
    expect(find.text('NUOVA TATTICA'), findsOneWidget);
    expect(bar.hitTestable(), findsNothing);
  });

  testWidgets('Lavagna: se lo schema non si salva il nome e la spiegazione '
      'restano, e si riprova dal foglio', (tester) async {
    final repo = _OfflineTactics();
    await startAppAt(
      tester,
      todayInItalyAt(17),
      overrides: [tacticsRepositoryProvider.overrideWithValue(repo)],
    );
    await goToPath(tester, '/lavagna');
    await tester.tap(find.byTooltip('Salva lo schema'));
    await tester.pumpAndSettle();
    final save = find.descendant(
      of: find.byType(EditorSheet),
      matching: find.widgetWithText(FilledButton, 'Salva'),
    );
    Future<void> trySave() async {
      await tester.tap(save);
      // L'immagine dello schema si disegna davvero (serve il tempo reale).
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 800)),
      );
      await tester.pumpAndSettle();
    }

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Dai un nome allo schema.'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Nome'),
      'Pressing alto',
    );
    await trySave();
    expect(find.textContaining('Nessuna connessione'), findsOneWidget);
    expect(find.text('Pressing alto'), findsOneWidget);

    repo.offline = false;
    await trySave();
    expect(find.byType(EditorSheet), findsNothing);
    expect(
      find.text('Schema "Pressing alto" salvato in Tattiche e schemi.'),
      findsOneWidget,
    );
  });
}

const _noNetwork = SocketException('rete assente');

class _OfflineTournaments extends DemoTournamentsRepository {
  @override
  Future<String> save(Tournament t) async => throw _noNetwork;
}

class _OfflineTrophies extends DemoTrophiesRepository {
  @override
  Future<void> delete(Trophy trophy) async => throw _noNetwork;
}

class _OfflineRules extends DemoRulesRepository {
  _OfflineRules() : super.unpublished();
  var offline = true;

  @override
  Future<void> saveArticle(RulesArticle article) async {
    if (offline) throw _noNetwork;
    return super.saveArticle(article);
  }
}

class _OfflineTactics extends DemoTacticsRepository {
  var offline = true;

  @override
  Future<void> save(
    Tactic tactic, {
    Uint8List? image,
    String imageContentType = 'image/jpeg',
  }) async {
    if (offline) throw _noNetwork;
    return super.save(tactic, image: image, imageContentType: imageContentType);
  }
}
