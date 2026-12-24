import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/features/chat/chat_repository.dart';
import 'package:milanac/features/direttivo/direttivo_page.dart';
import 'package:milanac/shared/ui.dart';

import 'helpers.dart';
import 'home_test.dart' show startAppAt, todayInItalyAt, weekdayInItalyAt;

/// La chat senza rete finché [online] non torna.
class _OfflineChat extends DemoChatRepository {
  bool online = false;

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
    if (!online) throw const SocketException('rete assente');
    return super.send(channelId, id: id, body: body, meta: meta);
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets(
    'Avviso a tutti senza rete: il testo resta nel foglio, si riprova',
    (tester) async {
      final chat = _OfflineChat();
      await startAppAt(
        tester,
        todayInItalyAt(17),
        overrides: [chatRepositoryProvider.overrideWithValue(chat)],
      );
      await goToSection(tester, 'Sala Direttivo');
      await tester.scrollUntilVisible(
        find.text('Avviso a tutti'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Avviso a tutti'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Invia'));
      await tester.pumpAndSettle();
      expect(find.text('Scrivi il testo dell\'avviso.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Si gioca alle 22');
      await tester.tap(find.text('Invia'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nessuna connessione'), findsOneWidget);
      expect(find.text('Si gioca alle 22'), findsOneWidget);
      chat.online = true;
      await tester.tap(find.text('Invia'));
      await tester.pumpAndSettle();
      expect(find.text('Si gioca alle 22'), findsNothing);
      expect(
        find.text('Avviso inviato in Comunicazioni a tutto il club.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Sala Direttivo: avviso in Comunicazioni e chat riservata', (
    tester,
  ) async {
    await startAppAt(tester, todayInItalyAt(17));
    await goToSection(tester, 'Sala Direttivo');
    expect(find.text('DA FARE OGGI'), findsOneWidget);
    expect(find.text('Senza risposta stasera'), findsOneWidget);
    expect(find.text('Video proposto'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Avviso a tutti'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avviso a tutti'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Stasera si gioca alle 22');
    await tester.tap(find.text('Invia'));
    await tester.pumpAndSettle();
    expect(
      find.text('Avviso inviato in Comunicazioni a tutto il club.'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Minuti voce del mese'),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    await goToSection(tester, 'Chat');
    // Il canale riservato compare (la demo è Direttivo), con il lucchetto.
    expect(find.text('Sala Direttivo'), findsOneWidget);
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    await tester.tap(find.text('Comunicazioni'));
    await tester.pumpAndSettle();
    expect(find.text('AVVISO DEL DIRETTIVO'), findsOneWidget);
    expect(find.text('Stasera si gioca alle 22'), findsOneWidget);
  });

  testWidgets(
    'Presenze di stasera: il Direttivo corregge anche dopo le 18:30',
    (tester) async {
      await startAppAt(tester, weekdayInItalyAt(18, 31));
      await goToSection(tester, 'Sala Direttivo');
      await tester.tap(find.text('Senza risposta stasera'));
      await tester.pumpAndSettle();
      expect(find.text('PRESENZE DI STASERA'), findsOneWidget);
      expect(find.textContaining('risposte chiuse alle 18:30'), findsOneWidget);
      expect(find.text('SENZA RISPOSTA · 4'), findsOneWidget);

      await tester.tap(find.text('Luca Bianchi'));
      await tester.pumpAndSettle();
      expect(find.text('Segna per lui (Direttivo):'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Presente'));
      await tester.pumpAndSettle();
      expect(find.text('SENZA RISPOSTA · 3'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Presente · segnata dal Direttivo'),
        100,
        scrollable: find.descendant(
          of: find.byType(TonightAttendancePage),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Presente · segnata dal Direttivo'), findsOneWidget);
    },
  );

  testWidgets('Rosa e squadre: i membri rimossi si vedono e si riattivano', (
    tester,
  ) async {
    await startAppAt(tester, todayInItalyAt(17));
    await goToSection(tester, 'Sala Direttivo');
    await scrollAndTap(tester, find.text('Rosa e squadre'));
    final page = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Gigi Ferri'),
      300,
      scrollable: page,
    );
    expect(find.text('RIMOSSI'), findsOneWidget);
    await tester.ensureVisible(find.text('Riattiva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Riattiva'));
    await tester.pumpAndSettle();
    expect(find.text('RIMOSSI'), findsNothing);
    expect(find.text('Gigi Ferri è di nuovo nella rosa.'), findsOneWidget);
    // I filtri restano in alto: ora contano anche lui.
    expect(find.widgetWithText(FilterPill, 'Tutte · 6'), findsOneWidget);
  });
}
