import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:milanac/core/errors.dart';
import 'package:milanac/features/presenze/answer_sheet.dart';
import 'package:milanac/features/presenze/attendance.dart';
import 'package:milanac/features/presenze/attendance_repository.dart';
import 'package:milanac/features/presenze/presenze_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'helpers.dart';
import 'home_test.dart' show italyAt, startAppAt;

/// Lunedì 12 ottobre 2026: una serata qualunque, senza eventi.
final _monday = DateTime(2026, 10, 12);
DateTime _at(int hour, [int minute = 0]) => italyAt(2026, 10, 12, hour, minute);

/// Un server che risponde quando vuole il test: [gate] ferma i salvataggi, [error] li rifiuta.
class _SlowServer extends DemoAttendanceRepository {
  _SlowServer() : super(today: _monday);
  Completer<void>? gate;
  Object? error;
  final saved = <AttendanceEntry>[];

  @override
  Future<void> save(AttendanceEntry entry) async {
    await gate?.future;
    if (error case final e?) throw e;
    saved.add(entry);
    await super.save(entry);
  }
}

Finder _answer(String label) => find.widgetWithText(OutlinedButton, label);

Future<_SlowServer> _open(WidgetTester tester, DateTime now) async {
  final server = _SlowServer();
  await startAppAt(
    tester,
    now,
    overrides: [attendanceRepositoryProvider.overrideWithValue(server)],
  );
  await goToSection(tester, 'Presenze');
  return server;
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  group('la risposta', () {
    testWidgets('"Assente" si salva al tocco, poi si può annullare', (
      tester,
    ) async {
      final server = await _open(tester, _at(17));
      expect(find.text('Annulla'), findsNothing);
      await tester.tap(_answer('Assente'));
      await tester.pumpAndSettle();
      expect(find.text('La tua risposta: Assente'), findsOneWidget);
      expect(find.text('Aggiungi il motivo'), findsOneWidget);

      // Prima non c'era nessuna risposta: si torna a "senza risposta".
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.text('La tua risposta, entro le 18:30'), findsOneWidget);
      expect(find.text('Annulla'), findsNothing);

      // Con una risposta di prima, torna quella.
      await tester.tap(_answer('Presente'));
      await tester.pumpAndSettle();
      await tester.tap(_answer('Assente'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.text('La tua risposta: Presente'), findsOneWidget);
      expect(server.saved.last.status, AttendanceStatus.presente);
    });

    testWidgets('il ritardo in un foglio solo: l\'ora e un motivo da toccare', (
      tester,
    ) async {
      final server = await _open(tester, _at(17));
      await tester.tap(_answer('In ritardo'));
      await tester.pumpAndSettle();
      for (final time in ['21:45', '22:00', '22:15', '22:30']) {
        expect(find.text(time), findsOneWidget);
      }
      expect(find.text('Altro orario'), findsOneWidget);
      await tester.tap(find.text('22:15'));
      await tester.tap(find.text('Studio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conferma'));
      await tester.pumpAndSettle();
      expect(
        find.text('La tua risposta: In ritardo, arrivo alle 22:15 · Studio'),
        findsOneWidget,
      );
      expect(server.saved.single.note, 'Studio');

      // La volta dopo il motivo è già scelto: basta confermare.
      await tester.tap(_answer('Presente'));
      await tester.pumpAndSettle();
      await tester.tap(_answer('In ritardo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conferma'));
      await tester.pumpAndSettle();
      expect(
        find.text('La tua risposta: In ritardo, arrivo alle 22:00 · Studio'),
        findsOneWidget,
      );
    });

    testWidgets('mentre salva si vede; dopo 10 secondi l\'errore e "Riprova"', (
      tester,
    ) async {
      final server = await _open(tester, _at(17));
      server.gate = Completer();
      await tester.tap(_answer('Presente'));
      await tester.pump();
      expect(
        find.descendant(
          of: _answer('Presente'),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      // Un secondo tocco non parte finché il primo non ha finito.
      expect(
        tester.widget<OutlinedButton>(_answer('Assente')).onPressed,
        isNull,
      );

      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(
        find.text('Nessuna connessione: controlla la rete e riprova.'),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(server.saved, isEmpty);

      server.gate = null;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(find.text('La tua risposta: Presente'), findsOneWidget);
      expect(find.textContaining('Nessuna connessione'), findsNothing);
    });

    testWidgets('un errore nel foglio resta nel foglio, con quello che si è '
        'scritto', (tester) async {
      final server = await _open(tester, _at(17));
      server.error = Exception('SocketException: rete');
      await tester.tap(_answer('In ritardo'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Treno in ritardo');
      await tester.tap(find.text('Conferma'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nessuna connessione'), findsOneWidget);
      expect(find.text('Treno in ritardo'), findsOneWidget);

      server.error = null;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'La tua risposta: In ritardo, arrivo alle 22:00 · Treno in ritardo',
        ),
        findsOneWidget,
      );
    });

    testWidgets('mentre il ritardo si salva l\'orologio non si apre sopra il '
        'foglio', (tester) async {
      final server = await _open(tester, _at(17));
      await tester.tap(_answer('In ritardo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Studio'));
      await tester.pumpAndSettle();
      server.gate = Completer();
      await tester.tap(find.text('Conferma'));
      await tester.pump();
      await tester.tap(find.text('Altro orario'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(Dialog), findsNothing);
      server.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AnswerSheet), findsNothing);
      expect(server.saved, hasLength(1));
    });

    testWidgets('dallo storico di un giocatore: una per volta, e si vede che '
        'salva', (tester) async {
      final server = await _open(tester, _at(17));
      await tapVisible(tester, find.text('Luca Bianchi'));
      await tester.pumpAndSettle();
      final sheet = find.byType(DraggableScrollableSheet);
      Finder inSheet(Finder f) => find.descendant(of: sheet, matching: f);
      server.gate = Completer();
      await tester.tap(inSheet(_answer('Presente')));
      await tester.pump();
      expect(inSheet(find.byType(CircularProgressIndicator)), findsOneWidget);
      // Un secondo tocco, impaziente: non salva e non chiude niente.
      await tester.tap(inSheet(_answer('Assente')), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      server.gate!.complete();
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.byType(PresenzePage), findsOneWidget);
      expect(find.text('Luca Bianchi: presente'), findsOneWidget);
      expect(server.saved.single.status, AttendanceStatus.presente);
    });

    test('"Annulla" del Direttivo rimanda indietro "non ha risposto"', () {
      Map<String, dynamic> sent({required bool auto}) => AttendanceEntry(
        playerId: 'p2',
        date: _monday,
        status: AttendanceStatus.assente,
        auto: auto,
      ).toMap();
      expect(sent(auto: true)['auto'], isTrue);
      // Una risposta vera non ne parla: decide il server.
      expect(sent(auto: false), isNot(contains('auto')));
    });

    testWidgets('fuori tempo lo si dice, senza "Riprova"', (tester) async {
      final server = await _open(tester, _at(18, 29));
      server.error = const PostgrestException(message: 'rls', code: '42501');
      await tester.tap(_answer('Presente'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Le risposte per stasera si sono chiuse alle 18:30 (ora italiana).',
        ),
        findsOneWidget,
      );
      expect(find.text('Riprova'), findsNothing);
    });

    testWidgets('si risponde per i prossimi 62 giorni, non di più', (
      tester,
    ) async {
      await _open(tester, _at(17));
      // Venerdì 11 dicembre è fra 60 giorni, lunedì 14 fra 63.
      await goToPath(tester, '/presenze?giorno=2026-12-11');
      expect(
        tester.widget<OutlinedButton>(_answer('Presente')).onPressed,
        isNotNull,
      );
      await goToPath(tester, '/presenze?giorno=2026-12-14');
      expect(
        tester.widget<OutlinedButton>(_answer('Presente')).onPressed,
        isNull,
      );
      expect(find.textContaining('per i prossimi 62 giorni'), findsOneWidget);
    });
  });

  group('dopo le 18:30', () {
    Future<_SlowServer> openAfter(
      WidgetTester tester,
      DateTime now, {
      AttendanceStatus? mine = AttendanceStatus.presente,
    }) async {
      final server = _SlowServer();
      if (mine != null) {
        await server.save(
          AttendanceEntry(playerId: 'demo', date: _monday, status: mine),
        );
      }
      await startAppAt(
        tester,
        now,
        overrides: [attendanceRepositoryProvider.overrideWithValue(server)],
      );
      return server;
    }

    testWidgets('chi aveva detto di esserci avvisa: "Non vengo più"', (
      tester,
    ) async {
      final server = await openAfter(tester, _at(20, 10));
      await tester.tap(find.text('Non vengo più'));
      await tester.pumpAndSettle();
      expect(find.text('Arrivo più tardi'), findsOneWidget);
      // Il motivo è facoltativo.
      await tester.tap(find.text('Avvisa il Direttivo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('La tua risposta: Assente'), findsOneWidget);
      expect(find.text('Fatto: il Direttivo è avvisato.'), findsOneWidget);
      expect(find.text('Non vengo più'), findsNothing);
      expect(server.saved.last.status, AttendanceStatus.assente);
    });

    testWidgets('"Arrivo più tardi": un orario dopo quello promesso', (
      tester,
    ) async {
      final server = await openAfter(tester, _at(21, 50));
      await tester.tap(find.text('Non vengo più'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Arrivo più tardi'));
      await tester.pumpAndSettle();
      // Le 21:45 sono passate: si parte dalle 22:00.
      expect(find.text('21:45'), findsNothing);
      expect(find.text('22:00'), findsOneWidget);
      await tester.tap(find.text('22:30'));
      await tester.tap(find.text('Avvisa il Direttivo'));
      await tester.pumpAndSettle();
      expect(find.text('Scrivi il motivo del ritardo.'), findsOneWidget);
      await tester.tap(find.text('Lavoro'));
      await tester.tap(find.text('Avvisa il Direttivo'));
      await tester.pumpAndSettle();
      expect(server.saved.last.arrivalTime, '22:30');
      expect(server.saved.last.status, AttendanceStatus.ritardo);
    });

    testWidgets('chi era assente, o non ha risposto, non ha niente da dire', (
      tester,
    ) async {
      await openAfter(tester, _at(19), mine: AttendanceStatus.assente);
      expect(find.text('Non vengo più'), findsNothing);
      expect(find.text('Aggiungi il motivo'), findsNothing);
    });

    test('dalle 18:30 alle 23:30 italiane, solo stasera', () {
      expect(lateChangeOpen(_monday, _at(18, 29)), isFalse);
      expect(lateChangeOpen(_monday, _at(18, 30)), isTrue);
      expect(lateChangeOpen(_monday, _at(23, 30)), isTrue);
      expect(lateChangeOpen(_monday, _at(23, 31)), isFalse);
      expect(lateChangeOpen(DateTime(2026, 10, 13), _at(20)), isFalse);
      expect(lateChangeOpen(DateTime(2026, 10, 11), _at(20)), isFalse);
    });

    test('gli orari proposti non passano al giorno dopo', () {
      DateTime clock(int h, int m) => DateTime.utc(2026, 10, 12, h, m);
      expect(arrivalTimes(clock(21, 30)), ['21:45', '22:00', '22:15', '22:30']);
      expect(arrivalTimes(clock(23, 15)), ['23:30', '23:45']);
    });
  });

  group('le presenze lette dal server', () {
    AttendanceEntry row(
      String id,
      int day,
      AttendanceStatus status, [
      int minute = 0,
    ]) => AttendanceEntry(
      playerId: id,
      date: DateTime(2026, 10, day),
      status: status,
      updatedAt: DateTime.utc(2026, 10, day, 12, minute),
    );
    String show(Iterable<AttendanceEntry> entries) => ([
      for (final e in entries) '${e.playerId}${e.date.day}${e.status.name[0]}',
    ]..sort()).join(' ');

    test('ogni riga una volta sola: vale l\'ultima scritta', () {
      const p = AttendanceStatus.presente, a = AttendanceStatus.assente;
      final rows = [row('a', 12, p), row('b', 12, p), row('a', 12, a, 5)];
      expect(show(mergeAnswers(rows, const {})), 'a12a b12p');

      // La risposta appena scritta da qui si vede subito…
      final mine = row('b', 12, a, 3);
      final written = {mine.key: (entry: mine, removed: false)};
      expect(show(mergeAnswers(rows, written)), 'a12a b12a');
      // …finché dal server non ne arriva una più nuova (il Direttivo l'ha corretta).
      expect(
        show(mergeAnswers([...rows, row('b', 12, p, 9)], written)),
        'a12a b12p',
      );
      // Tolta con "Annulla": sparisce anche se la vecchia riga è ancora in memoria.
      expect(
        show(mergeAnswers(rows, {mine.key: (entry: mine, removed: true)})),
        'a12a',
      );
    });

    test('lo storico si legge tutto, oltre le 1.000 righe per volta', () async {
      final asked = <(int, int)>[];
      final all = await readAllPages((from, to) async {
        asked.add((from, to));
        return [for (var i = from; i <= to && i < 2350; i++) i];
      });
      expect(all.length, 2350);
      expect(asked, [(0, 999), (1000, 1999), (2000, 2999)]);
    });

    test('il primo elenco arriva intero, poi si aggiorna', () async {
      const p = AttendanceStatus.presente, a = AttendanceStatus.assente;
      final past = Completer<List<AttendanceEntry>>();
      final live = StreamController<List<AttendanceEntry>>();
      final changes = StreamController<void>.broadcast();
      final written = <AnswerKey, WrittenAnswer>{};
      final seen = <String>[];
      final sub = joinAnswers(
        past: () => past.future,
        live: live.stream,
        changes: changes.stream,
        written: written,
      ).listen((e) => seen.add(show(e)));
      live.add([row('a', 12, p)]);
      await pumpEventQueue();
      expect(seen, isEmpty);
      past.complete([row('a', 9, a)]);
      await pumpEventQueue();
      final mine = row('b', 12, p, 1);
      written[mine.key] = (entry: mine, removed: false);
      changes.add(null);
      await pumpEventQueue();
      expect(seen, ['a12p a9a', 'a12p a9a b12p']);
      await sub.cancel();
      await live.close();
      await changes.close();
    });

    test('un errore di lettura arriva a chi guarda', () async {
      final live = StreamController<List<AttendanceEntry>>();
      addTearDown(live.close);
      final joined = joinAnswers(
        past: () async => throw const AppError('rete'),
        live: live.stream,
        changes: const Stream.empty(),
        written: const {},
      );
      await expectLater(joined, emitsError(isA<AppError>()));
    });
  });
}
