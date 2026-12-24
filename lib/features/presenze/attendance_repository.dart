import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/italian_time.dart';
import '../rosa/rosa_repository.dart' show serverNotUpdated;
import 'attendance.dart';
import 'evening.dart';

/// Quanti giorni di storico caricare.
const historyDays = 60;

/// Quanto si aspetta il server prima di dire che non risponde. A tempo scaduto la richiesta si
/// chiude davvero: se arrivasse dopo, cancellerebbe la risposta data nel frattempo.
const answerTimeout = Duration(seconds: 10);

abstract class AttendanceRepository {
  /// Tutte le presenze dal giorno [from] in poi, aggiornate in tempo reale.
  Stream<List<AttendanceEntry>> watchSince(DateTime from);
  Future<void> save(AttendanceEntry entry);

  /// Toglie una risposta appena data ("Annulla", se prima non ce n'era una).
  Future<void> remove(AttendanceEntry entry);

  /// Dopo le 18:30: stasera non vengo più oppure, con [arrival] ("22:30"), arrivo più tardi.
  /// La Sala Direttivo riceve un messaggio.
  Future<void> changeTonight({String? arrival, String? note});

  /// Sollecita chi non ha ancora risposto per stasera (solo il Direttivo). Restituisce a
  /// quanti arriva una notifica; null se hanno già risposto tutti.
  Future<int?> remindMissing();
}

final attendanceRepositoryProvider = Provider<AttendanceRepository>((ref) {
  if (AppConfig.isDemo) {
    return DemoAttendanceRepository(
      today: italianDay(ref.read(clockProvider)()),
    );
  }
  // Con un altro account si riparte da zero: le risposte scritte prima non restano.
  ref.watch(currentUserIdProvider);
  return _SupabaseAttendanceRepository(ref);
});

/// Le presenze degli ultimi [historyDays] giorni (e quelle già date per i prossimi), lette con
/// i permessi dell'utente: si ricaricano quando entra un altro account e quando cambia il giorno.
final attendanceProvider = StreamProvider<List<AttendanceEntry>>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return Stream.value(const []);
  final today = ref.watch(clockProvider.select((clock) => italianDay(clock())));
  final from = DateTime(today.year, today.month, today.day - historyDays);
  return ref.watch(attendanceRepositoryProvider).watchSince(from);
});

/// Tutte le righe di una lettura lunga, una pagina per volta: il server non ne manda mai più di
/// 1.000 insieme.
Future<List<T>> readAllPages<T>(
  Future<List<T>> Function(int from, int to) read, {
  int size = 1000,
}) async {
  final all = <T>[];
  while (true) {
    final page = await read(all.length, all.length + size - 1);
    all.addAll(page);
    if (page.length < size) return all;
  }
}

/// Le serate passate ([past], lette una volta sola), quelle che si seguono in tempo reale
/// ([live]) e le risposte appena scritte da qui ([written], a ogni [changes]): il primo elenco
/// arriva quando ci sono tutte e due le letture, così le statistiche non partono a metà.
Stream<List<AttendanceEntry>> joinAnswers({
  required Future<List<AttendanceEntry>> Function() past,
  required Stream<List<AttendanceEntry>> live,
  required Stream<void> changes,
  required Map<AnswerKey, WrittenAnswer> written,
}) {
  List<AttendanceEntry>? pastRows, liveRows;
  final subscriptions = <StreamSubscription<void>>[];
  late final StreamController<List<AttendanceEntry>> out;
  void emit() {
    if (out.isClosed || pastRows == null || liveRows == null) return;
    out.add(mergeAnswers([...pastRows!, ...liveRows!], written));
  }

  void fail(Object e, StackTrace s) {
    if (!out.isClosed) out.addError(e, s);
  }

  out = StreamController(
    onListen: () {
      past().then((rows) {
        pastRows = rows;
        emit();
      }, onError: fail);
      subscriptions
        ..add(
          live.listen(
            (rows) {
              liveRows = rows;
              emit();
            },
            onError: fail,
            onDone: out.close,
          ),
        )
        ..add(changes.listen((_) => emit()));
    },
    onCancel: () => Future.wait([for (final s in subscriptions) s.cancel()]),
  );
  return out.stream;
}

class _SupabaseAttendanceRepository implements AttendanceRepository {
  _SupabaseAttendanceRepository(this._ref);
  final Ref _ref;

  final _written = <AnswerKey, WrittenAnswer>{};
  final _changes = StreamController<void>.broadcast();

  SupabaseQueryBuilder get _table =>
      _ref.read(supabaseProvider).from('attendance');

  @override
  Stream<List<AttendanceEntry>> watchSince(DateTime from) {
    final today = italianDay(_ref.read(clockProvider)());
    // Ieri si corregge ancora la mattina dopo.
    final yesterday = dateKey(DateTime(today.year, today.month, today.day - 1));
    return joinAnswers(
      past: () => readAllPages((start, end) async {
        final rows = await _table
            .select()
            .gte('date', dateKey(from))
            .lt('date', yesterday)
            .order('date')
            .order('player_id')
            .range(start, end);
        return rows.map(AttendanceEntry.fromMap).toList();
      }),
      // Dal giorno più vicino: il server manda al massimo 1.000 righe per volta e così possono
      // restare fuori solo i giorni più lontani, mai stasera.
      live: _table
          .stream(primaryKey: ['id'])
          .gte('date', yesterday)
          .order('date', ascending: true)
          .map((rows) => rows.map(AttendanceEntry.fromMap).toList()),
      changes: _changes.stream,
      written: _written,
    );
  }

  /// La riga scritta si vede subito, anche se il tempo reale è scollegato.
  void _wrote(AttendanceEntry entry, {bool removed = false}) {
    _written[entry.key] = (entry: entry, removed: removed);
    _changes.add(null);
  }

  @override
  Future<void> save(AttendanceEntry e) async {
    final row = await _table
        .upsert(e.toMap(), onConflict: 'player_id,date')
        .retry(requestTimeout: answerTimeout)
        .select()
        .single();
    _wrote(AttendanceEntry.fromMap(row));
  }

  @override
  Future<void> remove(AttendanceEntry e) async {
    final rows = await _table
        .delete()
        .retry(requestTimeout: answerTimeout)
        .eq('player_id', e.playerId)
        .eq('date', dateKey(e.date))
        .select();
    // Dopo le 18:30 il database non la lascia togliere, e non dà errore.
    if (rows.isEmpty && !answersOpen(e.date, _ref.read(clockProvider)())) {
      throw const AppError(
        'Le risposte si sono chiuse alle $attendanceDeadlineLabel.',
      );
    }
    _wrote(
      rows.isEmpty ? e : AttendanceEntry.fromMap(rows.first),
      removed: true,
    );
  }

  @override
  Future<void> changeTonight({String? arrival, String? note}) async {
    final row = await _call('late_change', {
      'p_note': note,
      'p_arrival': arrival,
    });
    _wrote(AttendanceEntry.fromMap(Map<String, dynamic>.from(row as Map)));
  }

  @override
  Future<int?> remindMissing() async =>
      (await _call('remind_attendance') as num?)?.toInt();

  Future<Object?> _call(String name, [Map<String, dynamic>? params]) async {
    try {
      return await _ref
          .read(supabaseProvider)
          .rpc(name, params: params)
          .retry(requestTimeout: answerTimeout);
    } catch (e) {
      if (!isMissingFunction(e)) rethrow;
      throw const AppError(serverNotUpdated);
    }
  }
}

/// Storico di esempio in memoria (modalità demo e test), intorno a [today]
/// (il giorno italiano dell'orologio dell'app). Come nel club, le serate sono dal lunedì
/// al venerdì: lo storico sta sulle serate passate (una sì e una no) e la risposta già data
/// è per la prossima serata (stasera, nei giorni feriali).
class DemoAttendanceRepository implements AttendanceRepository {
  DemoAttendanceRepository({DateTime? today})
    : _today = dayOnly(today ?? italianDay(DateTime.now())) {
    final day = _today;
    final past = [
      for (var i = 1; i <= 20; i++)
        if (DateTime(day.year, day.month, day.day - i) case final d
            when isClubWeekday(d))
          d,
    ];
    var tonight = day;
    while (!isClubWeekday(tonight)) {
      tonight = DateTime(tonight.year, tonight.month, tonight.day + 1);
    }
    const pattern = {
      'p2': [
        AttendanceStatus.presente,
        AttendanceStatus.presente,
        AttendanceStatus.ritardo,
        AttendanceStatus.presente,
        AttendanceStatus.assente,
        AttendanceStatus.presente,
      ],
      'p3': [
        AttendanceStatus.presente,
        AttendanceStatus.assente,
        AttendanceStatus.presente,
        AttendanceStatus.presente,
        AttendanceStatus.presente,
        AttendanceStatus.ritardo,
      ],
      'p4': [
        AttendanceStatus.ritardo,
        AttendanceStatus.presente,
        AttendanceStatus.presente,
        AttendanceStatus.assente,
        AttendanceStatus.assente,
        AttendanceStatus.presente,
      ],
      'demo': [
        AttendanceStatus.presente,
        AttendanceStatus.presente,
        AttendanceStatus.presente,
        AttendanceStatus.presente,
        AttendanceStatus.ritardo,
        AttendanceStatus.presente,
      ],
    };
    pattern.forEach((player, statuses) {
      for (final (i, s) in statuses.indexed) {
        _entries.add(
          AttendanceEntry(
            playerId: player,
            date: past[2 * i + 1],
            status: s,
            arrivalTime: s == AttendanceStatus.ritardo
                ? '22:00'
                : AppConfig.defaultArrivalTime,
          ),
        );
      }
    });
    // Stasera (o la prossima serata): un giocatore ha già risposto.
    _entries.add(
      AttendanceEntry(
        playerId: 'p2',
        date: tonight,
        status: AttendanceStatus.ritardo,
        arrivalTime: '21:50',
        note: 'Esco tardi da lavoro',
      ),
    );
  }

  final DateTime _today;
  final _entries = <AttendanceEntry>[];
  final _controller = StreamController<List<AttendanceEntry>>.broadcast();

  void _emit() => _controller.add(List.of(_entries));

  @override
  Stream<List<AttendanceEntry>> watchSince(DateTime from) async* {
    yield List.of(_entries);
    yield* _controller.stream;
  }

  @override
  Future<void> save(AttendanceEntry e) async {
    _entries.removeWhere(
      (x) => x.playerId == e.playerId && x.date == dayOnly(e.date),
    );
    _entries.add(
      AttendanceEntry(
        playerId: e.playerId,
        date: dayOnly(e.date),
        status: e.status,
        arrivalTime: e.arrivalTime,
        note: e.note,
        // Come il database: chi risponde per un altro (il Direttivo) resta registrato.
        setBy: e.playerId == 'demo' ? null : 'demo',
      ),
    );
    _emit();
  }

  @override
  Future<void> remove(AttendanceEntry e) async {
    _entries.removeWhere((x) => x.key == (e.playerId, dayOnly(e.date)));
    _emit();
  }

  @override
  Future<void> changeTonight({String? arrival, String? note}) async {
    final mine = _entries.where((e) => e.key == ('demo', _today)).firstOrNull;
    if (mine == null || !mine.isPresent) {
      throw const AppError('Stasera risulti già assente: non serve avvisare.');
    }
    await save(
      AttendanceEntry(
        playerId: 'demo',
        date: _today,
        status: arrival == null
            ? AttendanceStatus.assente
            : AttendanceStatus.ritardo,
        arrivalTime: arrival ?? mine.arrivalTime,
        note: note,
      ),
    );
  }

  /// Come nel club, dove non tutti hanno le notifiche accese.
  @override
  Future<int?> remindMissing() async => 2;
}
