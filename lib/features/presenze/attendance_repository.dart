import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/config.dart';
import '../../core/italian_time.dart';
import 'attendance.dart';
import 'evening.dart';

/// Quanti giorni di storico caricare.
const historyDays = 60;

abstract class AttendanceRepository {
  /// Tutte le presenze dal giorno [from] in poi, aggiornate in tempo reale.
  Stream<List<AttendanceEntry>> watchSince(DateTime from);
  Future<void> save(AttendanceEntry entry);
}

final attendanceRepositoryProvider = Provider<AttendanceRepository>((ref) {
  if (AppConfig.isDemo) {
    return DemoAttendanceRepository(
      today: italianDay(ref.read(clockProvider)()),
    );
  }
  return _SupabaseAttendanceRepository(ref);
});

/// Le presenze degli ultimi [historyDays] giorni (e quelle già date per i prossimi),
/// lette con i permessi dell'utente: si ricaricano quando entra un altro account.
final attendanceProvider = StreamProvider<List<AttendanceEntry>>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return Stream.value(const []);
  final today = italianDay(ref.read(clockProvider)());
  final from = DateTime(today.year, today.month, today.day - historyDays);
  return ref.watch(attendanceRepositoryProvider).watchSince(from);
});

class _SupabaseAttendanceRepository implements AttendanceRepository {
  _SupabaseAttendanceRepository(this._ref);
  final Ref _ref;

  @override
  Stream<List<AttendanceEntry>> watchSince(DateTime from) => _ref
      .read(supabaseProvider)
      .from('attendance')
      .stream(primaryKey: ['id'])
      .gte('date', dateKey(from))
      // Dalla più nuova: il server manda al massimo 1000 righe per volta e, con più di
      // venti membri, 60 giorni sono di più. Così restano fuori le più vecchie, mai stasera.
      .order('date', ascending: false)
      .map((rows) => rows.map(AttendanceEntry.fromMap).toList());

  @override
  Future<void> save(AttendanceEntry e) async {
    await _ref
        .read(supabaseProvider)
        .from('attendance')
        .upsert(e.toMap(), onConflict: 'player_id,date');
  }
}

/// Storico di esempio in memoria (modalità demo e test), intorno a [today]
/// (il giorno italiano dell'orologio dell'app). Come nel club, le serate sono dal lunedì
/// al venerdì: lo storico sta sulle serate passate (una sì e una no) e la risposta già data
/// è per la prossima serata (stasera, nei giorni feriali).
class DemoAttendanceRepository implements AttendanceRepository {
  DemoAttendanceRepository({DateTime? today}) {
    final day = dayOnly(today ?? italianDay(DateTime.now()));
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
}
