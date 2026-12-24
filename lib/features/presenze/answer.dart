import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/italian_time.dart';
import '../../core/local_flags.dart';
import '../../shared/editor_sheet.dart';
import '../calendario/club_event.dart';
import 'answer_sheet.dart';
import 'answer_stamp.dart';
import 'attendance.dart';
import 'attendance_repository.dart';
import 'evening.dart';

/// Quanto si aspetta il server prima di dire che non risponde. Se poi risponde lo stesso, la
/// risposta si vede comunque: riscriverla non fa danni, ce n'è una per giocatore e giorno.
const answerTimeout = Duration(seconds: 10);

/// Le risposte che si stanno salvando: il pulsante toccato gira finché il server non risponde.
final savingAnswersProvider =
    NotifierProvider<SavingAnswers, Map<AnswerKey, AttendanceStatus>>(
      SavingAnswers.new,
    );

class SavingAnswers extends Notifier<Map<AnswerKey, AttendanceStatus>> {
  @override
  Map<AnswerKey, AttendanceStatus> build() => const {};

  void start(AnswerKey key, AttendanceStatus status) =>
      state = {...state, key: status};
  void end(AnswerKey key) => state = {...state}..remove(key);
}

/// L'ultima assenza segnata al tocco e la risposta che c'era prima (null = nessuna): si può
/// annullare finché non se ne dà un'altra.
typedef UndoableAbsence = ({AnswerKey key, AttendanceEntry? before});

final undoAbsenceProvider = NotifierProvider<UndoAbsence, UndoableAbsence?>(
  UndoAbsence.new,
);

class UndoAbsence extends Notifier<UndoableAbsence?> {
  @override
  UndoableAbsence? build() => null;

  void set(UndoableAbsence? absence) => state = absence;
}

/// Risposta (propria, o di un giocatore per mano del Direttivo).
Future<void> answerAttendance(
  BuildContext context,
  WidgetRef ref, {
  required String playerId,
  required DateTime day,
  required AttendanceStatus status,
  AttendanceEntry? current,
  ClubEvent? event,
  String? playerName,
}) => AttendanceAnswer(context, ref)(
  playerId: playerId,
  day: day,
  status: status,
  current: current,
  event: event,
  playerName: playerName,
);

/// Salva le risposte. Repository, avvisi e navigatore si prendono subito, quando nasce:
/// mentre un foglio è aperto la riga che l'ha aperto può sparire (alle 18:30 l'assenza
/// automatica la sposta in un altro elenco) senza che la risposta si perda.
class AttendanceAnswer {
  AttendanceAnswer(BuildContext context, WidgetRef ref)
    : _repository = ref.read(attendanceRepositoryProvider),
      _saving = ref.read(savingAnswersProvider.notifier),
      _undo = ref.read(undoAbsenceProvider.notifier),
      _flags = ref.read(localFlagsProvider),
      _myId = ref.read(currentUserIdProvider),
      _entries = ref.read(attendanceProvider).value ?? const [],
      _now = ref.read(clockProvider)(),
      _messenger = ScaffoldMessenger.of(context),
      _navigator = Navigator.of(context, rootNavigator: true);

  final AttendanceRepository _repository;
  final SavingAnswers _saving;
  final UndoAbsence _undo;
  final LocalFlags _flags;
  final String? _myId;

  /// Le risposte di prima: servono per le serate di fila.
  final List<AttendanceEntry> _entries;
  final DateTime _now;
  final ScaffoldMessengerState _messenger;
  final NavigatorState _navigator;

  /// L'ultimo motivo di un proprio ritardo: si ripropone già scelto.
  static const _lastReason = 'motivo_ritardo';

  DateTime get _today => italianDay(_now);

  /// "Presente" e "Assente" si salvano al tocco; il ritardo chiede in un foglio l'ora e il
  /// motivo. [playerName]: di chi è la risposta, quando il Direttivo segna per un altro.
  Future<void> call({
    required String playerId,
    required DateTime day,
    required AttendanceStatus status,
    AttendanceEntry? current,
    ClubEvent? event,
    String? playerName,
  }) async {
    final start = event?.startsAt ?? trainingOn(day).startsAt;
    final mine = playerId == _myId;
    AttendanceEntry entry([String? time, String? note]) => AttendanceEntry(
      playerId: playerId,
      date: day,
      status: status,
      arrivalTime: time ?? DateFormat('HH:mm').format(start),
      note: note,
    );
    if (status == AttendanceStatus.ritardo) {
      // Chi corregge un ritardo riparte da quello che aveva detto.
      final before = current?.status == status ? current : null;
      final reason =
          before?.note ?? (mine ? await _flags.getString(_lastReason) : null);
      late AttendanceEntry saved;
      final done = await _open(
        AnswerSheet(
          title: 'Arrivo in ritardo',
          intro: playerName,
          choices: const [AttendanceStatus.ritardo],
          from: start,
          time: before?.arrivalTime,
          reason: reason,
          save: (_, time, note) =>
              _sheetSave(saved = entry(time, note), _repository.save),
        ),
      );
      if (!done) return;
      if (mine) _flags.setString(_lastReason, saved.note!).ignore();
      _saved(saved, before: current, name: playerName);
      return;
    }
    // "Assente" toccato di nuovo: manca solo il motivo, e quello già scritto non si perde.
    if (status == AttendanceStatus.assente &&
        current?.status == status &&
        !current!.auto) {
      return addReason(current);
    }
    final answer = entry();
    await _tap(answer, () => _repository.save(answer), () {
      if (mine && status == AttendanceStatus.assente) {
        _undo.set((key: answer.key, before: current));
      }
      _saved(answer, before: current, name: playerName);
    });
  }

  /// Il motivo di un'assenza già salvata, facoltativo.
  Future<void> addReason(AttendanceEntry absence) async {
    final done = await _open(
      AnswerSheet(
        title: 'Motivo dell\'assenza',
        choices: const [AttendanceStatus.assente],
        from: trainingOn(absence.date).startsAt,
        reason: absence.note,
        action: 'Salva il motivo',
        save: (status, _, note) => _sheetSave(
          AttendanceEntry(
            playerId: absence.playerId,
            date: absence.date,
            status: status,
            arrivalTime: absence.arrivalTime,
            note: note,
          ),
          _repository.save,
        ),
      ),
    );
    // Il timbro c'è già stato con l'assenza.
    if (done) Haptics.confirm();
  }

  /// "Annulla": torna la risposta di prima, o nessuna.
  Future<void> undo(AttendanceEntry absence, AttendanceEntry? before) => _tap(
    absence,
    () =>
        before == null ? _repository.remove(absence) : _repository.save(before),
    () {
      _undo.set(null);
      Haptics.confirm();
    },
  );

  /// Dopo le 18:30, chi aveva detto di esserci: non vengo più, o arrivo più tardi.
  Future<void> changeTonight(AttendanceEntry mine) async {
    // Un quarto d'ora per volta dall'ora promessa o, se è già passata, da adesso.
    final hours = mine.arrivalTime.split(':').map(int.parse).toList();
    final day = mine.date;
    final expected = DateTime.utc(
      day.year,
      day.month,
      day.day,
      hours[0],
      hours[1],
    );
    final clock = italianClock(_now);
    final quarter = clock.subtract(Duration(minutes: clock.minute % 15));
    final done = await _open(
      AnswerSheet(
        title: 'Cambio di programma',
        intro: 'Il Direttivo riceve subito un messaggio in Sala Direttivo.',
        choices: const [AttendanceStatus.assente, AttendanceStatus.ritardo],
        from: quarter.isAfter(expected) ? quarter : expected,
        action: 'Avvisa il Direttivo',
        save: (status, time, note) => _sheetSave(
          AttendanceEntry(playerId: mine.playerId, date: day, status: status),
          (_) => _repository.changeTonight(arrival: time, note: note),
        ),
      ),
    );
    if (!done) return;
    Haptics.confirm();
    _messenger.showSnackBar(
      const SnackBar(content: Text('Fatto: il Direttivo è avvisato.')),
    );
  }

  Future<bool> _open(AnswerSheet sheet) async =>
      _navigator.mounted &&
      (await showEditorSheet<bool>(_navigator.context, builder: (_) => sheet) ??
          false);

  /// Salva da un foglio: l'errore, già in parole semplici, lo mostra lui.
  Future<void> _sheetSave(
    AttendanceEntry entry,
    Future<void> Function(AttendanceEntry) save,
  ) async {
    try {
      await _wait(entry, () => save(entry));
    } catch (e) {
      throw AppError(_errorText(e, entry));
    }
  }

  /// Salva da un pulsante. Se non va lo dice in basso, con "Riprova".
  Future<void> _tap(
    AttendanceEntry entry,
    Future<void> Function() save,
    VoidCallback done,
  ) async {
    try {
      await _wait(entry, save);
    } catch (e) {
      // Una risposta che le regole rifiutano non passa nemmeno la seconda volta.
      final refused =
          e is AppError ||
          e is PostgrestException && (e.code == '42501' || e.code == 'P0001');
      _messenger.showSnackBar(
        SnackBar(
          content: Text(_errorText(e, entry)),
          showCloseIcon: !refused,
          action: refused
              ? null
              : SnackBarAction(
                  label: 'Riprova',
                  onPressed: () => _tap(entry, save, done).ignore(),
                ),
        ),
      );
      return;
    }
    done();
  }

  Future<void> _wait(
    AttendanceEntry entry,
    Future<void> Function() save,
  ) async {
    // L'errore di prima non resta sotto la risposta nuova.
    _messenger.hideCurrentSnackBar();
    _saving.start(entry.key, entry.status);
    try {
      await save().timeout(answerTimeout);
    } finally {
      _saving.end(entry.key);
    }
  }

  String _errorText(Object e, AttendanceEntry entry) => answerErrorText(
    e,
    mine: entry.playerId == _myId,
    tonight: entry.date == _today,
  );

  /// La propria risposta si festeggia; di quella data per un altro si dice il nome, con
  /// "Annulla": in un elenco è facile toccare quello accanto.
  void _saved(AttendanceEntry entry, {AttendanceEntry? before, String? name}) {
    Haptics.confirm();
    if (entry.playerId != _myId) {
      if (name == null) return;
      _messenger.showSnackBar(
        SnackBar(
          content: Text('$name: ${entry.status.label.toLowerCase()}'),
          persist: false,
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: 'Annulla',
            onPressed: () => _tap(
              before ?? entry,
              () => before == null
                  ? _repository.remove(entry)
                  : _repository.save(before),
              Haptics.confirm,
            ).ignore(),
          ),
        ),
      );
      return;
    }
    if (!_navigator.mounted) return;
    showAnswerStamp(
      _navigator.overlay!,
      status: entry.status,
      arrivalTime: entry.arrivalTime,
      // Solo per stasera: rispondere per un altro giorno non allunga la serie di oggi.
      streak: entry.date != _today
          ? 0
          : attendanceStreak(entry.playerId, [
              ..._entries.where((e) => e.key != entry.key),
              entry,
            ], _today),
    );
  }
}

/// Testo per una risposta non salvata. Chi risponde per sé fuori tempo viene fermato dalle
/// regole del database (42501): glielo si dice in chiaro. [tonight]: la risposta è per oggi.
String answerErrorText(Object e, {required bool mine, bool tonight = true}) =>
    mine && e is PostgrestException && e.code == '42501'
    ? tonight
          ? 'Le risposte per stasera si sono chiuse alle '
                '$attendanceDeadlineLabel (ora italiana).'
          : 'Per quel giorno non si può rispondere.'
    : friendlyError(e, action: 'Risposta non salvata');
