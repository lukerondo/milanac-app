import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/auth/profile.dart';
import 'package:milanac/core/auth/providers.dart';
import 'package:milanac/core/errors.dart';
import 'package:milanac/core/push/push_service.dart';
import 'package:milanac/features/carta/carta_page.dart';
import 'package:milanac/features/chat/chat_repository.dart';
import 'package:milanac/features/direttivo/direttivo_todo.dart';
import 'package:milanac/features/moderazione/moderation_repository.dart';
import 'package:milanac/features/rosa/member.dart';
import 'package:milanac/features/rosa/rosa_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'chat_test.dart'
    show history, openChannel, openSearch, searchFor, startChat;
import 'helpers.dart';
import 'home_test.dart' show todayAt;

/// Il messaggio di Luca Bianchi in Generale, dalla chat di esempio.
const lucaSays = 'Ci sono 💪';

ChatMessage incoming(
  String body, {
  String author = 'p3',
  String channel = 'c-tattiche',
  String id = 'nuovo',
  Map<String, dynamic> meta = const {},
}) => ChatMessage(
  id: id,
  channelId: channel,
  authorId: author,
  body: body,
  meta: meta,
  createdAt: todayAt(20),
);

/// Segnala un messaggio di p3 come farebbe un altro membro.
Future<void> reportLuca(ProviderContainer container) => container
    .read(moderationRepositoryProvider)
    .report(
      memberId: 'p3',
      reason: ReportReason.offese,
      message: ChatMessage(
        id: 'm2',
        channelId: 'c-main',
        authorId: 'p3',
        body: lucaSays,
        createdAt: todayAt(18),
      ),
      note: 'Non è la prima volta',
    );

/// Apre le segnalazioni con quella di Luca già arrivata, senza l'avviso in basso.
Future<void> openReports(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await reportLuca(container);
  await tester.pumpAndSettle();
  messengerKey.currentState!.clearSnackBars();
  await goToPath(tester, '/direttivo/segnalazioni');
}

Future<Member> member(ProviderContainer container, String id) async =>
    (await container.read(rosaProvider.future)).firstWhere((m) => m.id == id);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  /// Tiene premuto [text] nella conversazione e sceglie [action] dal menu.
  Future<void> choose(WidgetTester tester, String text, String action) async {
    await tester.longPress(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  group('segnalare', () {
    testWidgets(
      'un messaggio: si sceglie il motivo, si riceve la conferma e il '
      'Direttivo lo trova tra le cose da fare',
      (tester) async {
        final container = await startChat(tester);
        await openChannel(tester, 'Generale');
        await choose(tester, lucaSays, 'Segnala');
        expect(find.text('SEGNALA IL MESSAGGIO'), findsOneWidget);
        expect(find.text('Luca Bianchi: $lucaSays'), findsOneWidget);
        expect(
          find.text(
            'La legge solo il Direttivo, con il tuo nome. Luca Bianchi non riceve '
            'nessun avviso.',
          ),
          findsOneWidget,
        );

        // Senza motivo non parte.
        final send = find.text('Invia la segnalazione');
        await tester.ensureVisible(send);
        await tester.tap(send);
        await tester.pumpAndSettle();
        expect(find.text('Scegli il motivo.'), findsOneWidget);

        await tester.ensureVisible(find.text('Offese o insulti'));
        await tester.tap(find.text('Offese o insulti'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(send);
        await tester.tap(send);
        await tester.pumpAndSettle();
        expect(find.text('Segnalazione inviata'), findsOneWidget);
        await tester.tap(find.text('Chiudi'));
        await tester.pumpAndSettle();
        // Il messaggio resta: decide il Direttivo.
        expect(find.text(lucaSays), findsOneWidget);

        messengerKey.currentState!.clearSnackBars();
        await goToSection(tester, 'Sala Direttivo');
        expect(container.read(direttivoTodoProvider).reports, 1);
        await tester.tap(find.text('Segnalazione'));
        await tester.pumpAndSettle();
        expect(find.text('SEGNALAZIONI'), findsOneWidget);
        expect(find.text(lucaSays), findsOneWidget);
        expect(find.textContaining('Messaggio in Generale, '), findsOneWidget);
        expect(find.text('Offese o insulti'), findsOneWidget);
        expect(find.textContaining('Da Demo Direttivo, '), findsOneWidget);
      },
    );

    testWidgets('dalla conferma si può anche bloccare', (tester) async {
      final container = await startChat(tester);
      await openChannel(tester, 'Generale');
      await choose(tester, lucaSays, 'Segnala');
      await tester.tap(find.text('Spam o pubblicità'));
      await tester.ensureVisible(find.text('Invia la segnalazione'));
      await tester.tap(find.text('Invia la segnalazione'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blocca'));
      await tester.pumpAndSettle();
      expect(await container.read(blockedMembersProvider.future), {'p3'});
      expect(find.text(lucaSays), findsNothing);
    });

    testWidgets('la notifica in Sala Direttivo non ripete il messaggio e porta '
        'alla pagina', (tester) async {
      final container = await startChat(tester);
      await reportLuca(container);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);
      messengerKey.currentState!.clearSnackBars();
      await openChannel(tester, 'Sala Direttivo');
      final notice = find.textContaining('È arrivata una segnalazione');
      expect(notice, findsOneWidget);
      expect(find.textContaining(lucaSays), findsNothing);
      await tester.tap(notice);
      await tester.pumpAndSettle();
      expect(find.text('SEGNALAZIONI'), findsOneWidget);
      expect(find.text('Non è la prima volta'), findsOneWidget);
    });

    testWidgets('una persona, dalla sua carta: mai se stessi', (tester) async {
      await startChat(tester);
      final context = tester.element(find.byType(Scaffold).first);
      openPlayerCard(context, 'demo');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Segnala o blocca'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      openPlayerCard(context, 'p2');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Segnala o blocca'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Segnala Marco Rossi'));
      await tester.pumpAndSettle();
      expect(find.text('SEGNALA MARCO ROSSI'), findsOneWidget);
    });

    testWidgets('chi segnala uno del Direttivo sa chi leggerà', (tester) async {
      final roster = DemoRosaRepository(
        extraMembers: [
          Member(
            id: 'capo',
            displayName: 'Sara Conti',
            role: ClubRole.direttivo,
            joinedAt: DateTime(2025),
          ),
        ],
      );
      final repo = DemoChatRepository();
      await startChat(
        tester,
        repo: repo,
        overrides: [rosaRepositoryProvider.overrideWithValue(roster)],
      );
      repo.receive(incoming('Decido io', author: 'capo'));
      await openChannel(tester, 'Tattiche & Schemi');
      await choose(tester, 'Decido io', 'Segnala');
      expect(
        find.textContaining('La leggono solo gli altri del Direttivo'),
        findsOneWidget,
      );
    });
  });

  group('decidere', () {
    testWidgets('"Elimina il messaggio" lo toglie dalla chat e chiude la '
        'segnalazione', (tester) async {
      final container = await startChat(tester);
      await openReports(tester, container);
      await tester.tap(find.text('Elimina il messaggio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();
      expect(
        await container.read(chatRepositoryProvider).message('m2'),
        isNull,
      );
      expect(find.text('Elimina il messaggio'), findsNothing);
      expect(
        find.textContaining('Messaggio eliminato da Demo Direttivo'),
        findsOneWidget,
      );
      expect(container.read(direttivoTodoProvider).reports, 0);
      expect((await member(container, 'p3')).active, isTrue);
    });

    testWidgets('"Sospendi" elimina il messaggio e chi l\'ha scritto non entra '
        'più', (tester) async {
      final container = await startChat(tester);
      await openReports(tester, container);
      await tester.tap(find.text('Sospendi'));
      await tester.pumpAndSettle();
      expect(find.text('Sospendere Luca Bianchi?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Sospendi'));
      await tester.pumpAndSettle();
      expect((await member(container, 'p3')).active, isFalse);
      expect(
        await container.read(chatRepositoryProvider).message('m2'),
        isNull,
      );
    });

    testWidgets('"Archivia" lascia tutto com\'è', (tester) async {
      final container = await startChat(tester);
      await openReports(tester, container);
      await tester.tap(find.text('Archivia'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Archiviata da'), findsOneWidget);
      expect(
        await container.read(chatRepositoryProvider).message('m2'),
        isNotNull,
      );
      expect((await member(container, 'p3')).active, isTrue);
    });

    testWidgets('di una persona non c\'è un messaggio da eliminare', (
      tester,
    ) async {
      final container = await startChat(tester);
      await container
          .read(moderationRepositoryProvider)
          .report(memberId: 'p2', reason: ReportReason.altro);
      await goToPath(tester, '/direttivo/segnalazioni');
      expect(
        find.text('Segnalata la persona, non un messaggio'),
        findsOneWidget,
      );
      expect(find.text('Elimina il messaggio'), findsNothing);
      expect(find.text('Sospendi'), findsOneWidget);
    });

    testWidgets('aperta da una notifica: indietro porta alla Sala Direttivo', (
      tester,
    ) async {
      await startChat(tester);
      await goToPath(tester, '/direttivo/segnalazioni');
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('DA FARE OGGI'), findsOneWidget);
    });

    test('lo stesso messaggio segnalato da più persone è una cosa sola', () {
      ContentReport report(
        String id, {
        String? message,
        DateTime? handled,
        String who = 'p3',
      }) => ContentReport(
        id: id,
        memberId: who,
        reason: ReportReason.altro,
        createdAt: DateTime(2026, 11, 17),
        messageId: message,
        handledAt: handled,
      );
      final cases = reportCases([
        report('a', message: 'm1'),
        report('b', message: 'm1'),
        report('c', message: 'm2'),
        // Una persona, e una già decisa sullo stesso messaggio: per conto loro.
        report('d'),
        report('e'),
        report('f', message: 'm1', handled: DateTime(2026, 11, 18)),
      ]);
      expect(
        [
          for (final c in cases) [for (final r in c) r.id].join(),
        ],
        ['ab', 'c', 'd', 'e', 'f'],
      );
    });

    testWidgets('le parole non ammesse si scrivono una per riga', (
      tester,
    ) async {
      final container = await startChat(tester);
      await goToPath(tester, '/direttivo/segnalazioni');
      await tester.tap(find.text('Parole non ammesse'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Scemo\nstupido, scemo');
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();
      expect(await container.read(moderationRepositoryProvider).bannedWords(), [
        'scemo',
        'stupido',
      ]);
      expect(find.text('scemo, stupido'), findsOneWidget);
    });
  });

  testWidgets('un messaggio con una parola non ammessa torna nella riga di '
      'scrittura, da correggere', (tester) async {
    final container = await startChat(tester, repo: _NoScemo());
    await openChannel(tester, 'Generale');
    await choose(tester, lucaSays, 'Rispondi');
    await tester.enterText(find.byType(TextField), 'Sei scemo');
    await tester.pump();
    await tester.tap(find.byTooltip('Invia'));
    await tester.pumpAndSettle();
    expect(find.text(_NoScemo.reason), findsOneWidget);
    expect(find.textContaining('Non inviato'), findsNothing);
    expect(find.text('Rispondi a Luca Bianchi'), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'Sei scemo');
    // Si continua a scrivere dalla fine.
    expect(field.controller!.selection.baseOffset, 'Sei scemo'.length);

    messengerKey.currentState!.clearSnackBars();
    await tester.enterText(find.byType(TextField), 'Sei forte');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Invia'));
    await tester.pumpAndSettle();
    final sent = history(container, 'c-main').messages.first;
    expect((sent.body, sent.replyTo, sent.failed), ('Sei forte', 'm2', false));
  });

  group('bloccare', () {
    testWidgets('nasconde i suoi messaggi in chat, nelle citazioni, nella '
        'ricerca e nel conto dei non letti', (tester) async {
      // Le 20 come nell'app di prova: con l'ora vera, di sera tardi, il messaggio qui
      // sotto risulterebbe già letto.
      final repo = DemoChatRepository(clock: () => todayAt(20));
      // Marco cita Luca: la citazione non deve far leggere quello che ha scritto.
      repo.receive(
        ChatMessage(
          id: 'cita',
          channelId: 'c-main',
          authorId: 'p2',
          body: 'Bene!',
          replyTo: 'm2',
          createdAt: todayAt(19),
        ),
      );
      final container = await startChat(tester, repo: repo);
      int unread() =>
          container.read(chatOverviewProvider).value!['c-main']!.unread;
      expect(unread(), 3);
      await repo.setBlocked('p3', true);
      await tester.pumpAndSettle();
      expect(unread(), 2);
      await repo.setBlocked('p3', false);
      await openChannel(tester, 'Generale');
      expect(find.text(lucaSays), findsNWidgets(2));
      await choose(tester, lucaSays, 'Blocca Luca Bianchi');
      expect(find.text('Bloccare Luca Bianchi?'), findsOneWidget);
      await tester.tap(find.text('Blocca'));
      await tester.pumpAndSettle();

      expect(find.text(lucaSays), findsNothing);
      expect(find.text('Il gol di ieri 🔥'), findsNothing);
      expect(find.text('Bene!'), findsOneWidget);
      expect(
        find.text('Messaggio di una persona che hai bloccato'),
        findsOneWidget,
      );
      // Dall'avviso si segnala ancora proprio quel messaggio.
      await tester.tap(find.text('Segnala'));
      await tester.pumpAndSettle();
      expect(find.text('Luca Bianchi: $lucaSays'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await openSearch(tester);
      await searchFor(tester, 'Ci sono');
      expect(find.textContaining('Nessun messaggio con'), findsOneWidget);
    });

    testWidgets('niente avvisi in app dai suoi messaggi, ma gli avvisi del '
        'Direttivo sì', (tester) async {
      final repo = DemoChatRepository();
      await repo.setBlocked('p3', true);
      await startChat(tester, repo: repo);
      repo.receive(incoming('Mi leggi?'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      repo.receive(
        incoming(
          'Domani niente allenamento',
          id: 'avviso',
          meta: const {'type': 'announcement'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Domani niente allenamento'), findsOneWidget);
      messengerKey.currentState!.clearSnackBars();
      await tester.pumpAndSettle();
      // Anche in chat: l'avviso resta, il messaggio no.
      await openChannel(tester, 'Tattiche & Schemi');
      expect(find.text('Domani niente allenamento'), findsOneWidget);
      expect(find.text('Mi leggi?'), findsNothing);
    });

    testWidgets('si sblocca da Impostazioni, Persone bloccate', (tester) async {
      final repo = DemoChatRepository();
      await repo.setBlocked('p3', true);
      await startChat(tester, repo: repo);
      await goToSection(tester, 'Impostazioni');
      await scrollAndTap(tester, find.text('Persone bloccate'));
      expect(find.text('PERSONE BLOCCATE'), findsOneWidget);
      expect(find.text('Luca Bianchi'), findsOneWidget);
      await tester.tap(find.text('Sblocca'));
      await tester.pumpAndSettle();
      expect(find.text('Luca Bianchi'), findsNothing);
      expect(find.textContaining('Non hai bloccato nessuno'), findsOneWidget);
      await openChannel(tester, 'Generale');
      expect(find.text(lucaSays), findsOneWidget);
    });

    testWidgets('se il blocco non riesce lo si dice e il messaggio resta', (
      tester,
    ) async {
      await startChat(tester, repo: _NoBlocks());
      await openChannel(tester, 'Generale');
      await choose(tester, lucaSays, 'Blocca Luca Bianchi');
      await tester.tap(find.text('Blocca'));
      await tester.pumpAndSettle();
      expect(find.text(serverNotUpdated), findsOneWidget);
      expect(find.text(lucaSays), findsOneWidget);
    });
  });

  testWidgets('i propri messaggi non si segnalano; il menu intero sta anche '
      'su un telefono piccolo', (tester) async {
    final repo = DemoChatRepository();
    repo.receive(incoming('Scrivo io', author: 'demo', channel: 'c-futuro'));
    await startChat(tester, repo: repo);
    // Un telefono da 320 per 568: il mezzo schermo di serie non basterebbe.
    tester.view.physicalSize = const Size(960, 1704);
    await tester.pumpAndSettle();
    await openChannel(tester, 'MILANAC FUTURO');
    await tester.longPress(find.text('Scrivo io'));
    await tester.pumpAndSettle();
    expect(find.text('Elimina messaggio'), findsOneWidget);
    expect(find.text('Segnala'), findsNothing);
    expect(find.textContaining('Blocca '), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Indietro'));
    await tester.pumpAndSettle();

    await openChannel(tester, 'Generale');
    await tester.longPress(find.text(lucaSays));
    await tester.pumpAndSettle();
    for (final action in [
      'Rispondi',
      'Copia testo',
      'Segnala',
      'Blocca Luca Bianchi',
      'Elimina messaggio',
    ]) {
      expect(find.text(action).hitTestable(), findsOneWidget, reason: action);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('chi non è del Direttivo non legge le segnalazioni', (
    tester,
  ) async {
    final container = await startChat(tester);
    await reportLuca(container);
    container
        .read(demoProfileProvider.notifier)
        .update(
          (p) => Profile(
            id: p.id,
            displayName: p.displayName,
            role: ClubRole.giocatore,
            registrationCompleted: true,
            rulesAcceptedVersion: p.rulesAcceptedVersion,
          ),
        );
    await tester.pumpAndSettle();
    expect(await container.read(reportsProvider.future), isEmpty);
  });
}

/// Il server rifiuta una parola, come il controllo della migrazione 0051.
class _NoScemo extends DemoChatRepository {
  static const reason =
      'Il messaggio contiene una parola non ammessa nel club: cambiala e riprova';

  @override
  Future<ChatMessage> send(
    String channelId, {
    String? id,
    String? body,
    Uint8List? image,
    Uint8List? audio,
    int? durationS,
    Uint8List? replay,
    String? replyTo,
    Map<String, dynamic>? meta,
  }) async {
    if (body?.contains('scemo') ?? false) {
      throw const PostgrestException(message: reason, code: 'P0001');
    }
    return super.send(
      channelId,
      id: id,
      body: body,
      image: image,
      audio: audio,
      durationS: durationS,
      replay: replay,
      replyTo: replyTo,
      meta: meta,
    );
  }
}

/// Il server non ha ancora la tabella dei blocchi.
class _NoBlocks extends DemoChatRepository {
  @override
  Future<void> setBlocked(String memberId, bool blocked) async =>
      throw const AppError(serverNotUpdated);
}
