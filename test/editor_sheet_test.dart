import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/core/clock.dart';
import 'package:milanac/core/theme.dart';
import 'package:milanac/shared/editor_sheet.dart';

/// Un foglio con un campo solo; "Salva" senza testo mostra l'errore.
class _Demo extends StatefulWidget {
  const _Demo({required this.long, this.server});

  /// Più alto dello schermo: i campi scorrono.
  final bool long;

  /// La risposta del server, se si fa aspettare.
  final Future<void>? server;

  @override
  State<_Demo> createState() => _DemoState();
}

class _DemoState extends State<_Demo> {
  final _name = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.isEmpty) return setState(() => _error = 'Manca il titolo.');
    setState(() => _saving = true);
    await widget.server;
    if (mounted) Navigator.of(context).pop('salvato');
  }

  @override
  Widget build(BuildContext context) => EditorSheet(
    title: 'Nuovo evento',
    changed: () => _name.text.isNotEmpty,
    saving: _saving,
    error: _error,
    fields: [
      TextField(controller: _name),
      TextButton(
        onPressed: () => showDatePicker(
          context: context,
          firstDate: DateTime(2026),
          lastDate: DateTime(2027),
        ),
        child: const Text('Giorno'),
      ),
      if (widget.long) const SizedBox(height: 900),
    ],
    actions: [FilledButton(onPressed: _save, child: const Text('Salva'))],
  );
}

void main() {
  /// Che cosa ha restituito l'ultimo foglio chiuso (null = niente).
  String? result;

  Future<void> open(
    WidgetTester tester, {
    bool long = false,
    Future<void>? server,
  }) async {
    result = 'aperto';
    tester.view.physicalSize = const Size(1080, 2000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => result = await showEditorSheet<String>(
                  context,
                  builder: (_) => _Demo(long: long, server: server),
                ),
                child: const Text('Apri'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    expect(find.text('NUOVO EVENTO'), findsOneWidget);
  }

  testWidgets('Senza modifiche si chiude subito: con la X, indietro o fuori', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    expect(find.byType(EditorSheet), findsNothing);
    expect(result, isNull);

    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(EditorSheet), findsNothing);

    await tester.tap(find.text('Apri'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(180, 10));
    await tester.pumpAndSettle();
    expect(find.byType(EditorSheet), findsNothing);
  });

  testWidgets('Con qualcosa di scritto chiede prima di uscire; trascinarlo non '
      'lo chiude', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Coppa');
    await tester.drag(find.text('NUOVO EVENTO'), const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(find.text('NUOVO EVENTO'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Uscire senza salvare?'), findsOneWidget);
    await tester.tap(find.text('Continua a scrivere'));
    await tester.pumpAndSettle();
    expect(find.text('Coppa'), findsOneWidget);

    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Esci'));
    await tester.pumpAndSettle();
    expect(find.byType(EditorSheet), findsNothing);
    expect(result, isNull);
  });

  testWidgets('L\'errore sta dentro il foglio, in vista sopra il pulsante; chi '
      'salva esce senza domande', (tester) async {
    await open(tester, long: true);
    await tester.ensureVisible(find.text('Salva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    final error = tester.getRect(find.text('Manca il titolo.'));
    expect(error.bottom, lessThan(tester.getRect(find.text('Salva')).top));
    expect(error.top, greaterThan(0));

    await tester.enterText(find.byType(TextField), 'Coppa');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Salva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(find.text('Uscire senza salvare?'), findsNothing);
    expect(result, 'salvato');
  });

  testWidgets('Mentre salva i campi sono fermi: un calendario aperto adesso si '
      'chiuderebbe al posto del foglio', (tester) async {
    final server = Completer<void>();
    await open(tester, server: server.future);
    await tester.enterText(find.byType(TextField), 'Coppa');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva'));
    await tester.pump();
    await tester.tap(find.text('Giorno'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    server.complete();
    await tester.pumpAndSettle();
    expect(find.byType(EditorSheet), findsNothing);
    expect(result, 'salvato');
  });

  test('l\'orologio si riguarda alle 18:30 e a mezzanotte italiane', () {
    Duration from(String instant) => untilNextTurn(DateTime.parse(instant));
    // Inverno: 17:00 e 19:00 italiane.
    expect(
      from('2026-12-24T16:00:00Z'),
      const Duration(hours: 1, minutes: 30, seconds: 1),
    );
    expect(from('2026-12-24T18:00:00Z'), const Duration(hours: 5, seconds: 1));
    // Alle 18:30 in punto tocca già alla mezzanotte.
    expect(
      from('2026-12-24T17:30:00Z'),
      const Duration(hours: 5, minutes: 30, seconds: 1),
    );
    // Estate, con un telefono in un altro fuso.
    expect(
      from('2026-07-01T10:00:00-05:00'),
      const Duration(hours: 1, minutes: 30, seconds: 1),
    );
    // La notte dell'ora legale dura 23 ore: dalla mezzanotte del 28 marzo alle 18:30.
    expect(
      from('2027-03-27T23:00:00Z'),
      const Duration(hours: 17, minutes: 30, seconds: 1),
    );
  });
}
