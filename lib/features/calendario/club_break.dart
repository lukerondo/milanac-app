import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/auth/providers.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/teams.dart';
import 'club_event.dart';

/// Una pausa del club (tabella `club_breaks`): in quei giorni niente allenamento, quindi
/// niente risposte da dare, promemoria né assenze. Una partita in calendario vale comunque.
@immutable
class ClubBreak {
  const ClubBreak({
    this.id = '',
    required this.startsOn,
    required this.endsOn,
    this.team,
    this.reason = '',
  });

  factory ClubBreak.fromMap(Map<String, dynamic> m) => ClubBreak(
    id: m['id'] as String,
    startsOn: DateTime.parse(m['starts_on'] as String),
    endsOn: DateTime.parse(m['ends_on'] as String),
    team: Team.parse(m['team'] as String?),
    reason: (m['reason'] as String?) ?? '',
  );

  final String id;

  /// Primo e ultimo giorno (italiani), compresi.
  final DateTime startsOn;
  final DateTime endsOn;

  /// null = tutto il club.
  final Team? team;

  /// "Natale", "Ferragosto" (facoltativo).
  final String reason;

  bool get oneDay => startsOn == endsOn;

  bool includes(DateTime day) =>
      !day.isBefore(startsOn) && !day.isAfter(endsOn);

  Map<String, dynamic> toMap() => {
    'starts_on': DateFormat('yyyy-MM-dd').format(startsOn),
    'ends_on': DateFormat('yyyy-MM-dd').format(endsOn),
    'team': team?.name,
    'reason': reason.trim(),
  };

  ClubBreak withId(String id) => ClubBreak(
    id: id,
    startsOn: startsOn,
    endsOn: endsOn,
    team: team,
    reason: reason,
  );

  @override
  bool operator ==(Object other) =>
      other is ClubBreak &&
      other.id == id &&
      other.startsOn == startsOn &&
      other.endsOn == endsOn &&
      other.team == team &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(id, startsOn, endsOn, team, reason);
}

/// "gio 24 dicembre" oppure "da gio 24 dicembre a mer 6 gennaio".
String breakDays(DateTime from, DateTime to) {
  final f = DateFormat('EEE d MMMM', 'it');
  return from == to ? f.format(from) : 'da ${f.format(from)} a ${f.format(to)}';
}

/// La pausa che ferma [teams] il giorno [day] (null = si gioca). Chi gioca in tutte e due
/// le squadre si ferma solo se sono ferme tutte e due, come `club_on_break` sul server.
ClubBreak? breakOn(Iterable<ClubBreak> breaks, DateTime day, Set<Team> teams) {
  final today = breaks.where((b) => b.includes(day)).toList();
  final everyone = today.where((b) => b.team == null).firstOrNull;
  if (everyone != null || teams.isEmpty) return everyone;
  final stopped = teams.every((t) => today.any((b) => b.team == t));
  return stopped
      ? today.firstWhere((b) => b.team != null && teams.contains(b.team))
      : null;
}

// ------------------------------------------------------------------ feste

/// Giorni di festa in Italia (e le due vigilie), dove di solito non si gioca. I giorni
/// vicini della stessa festa hanno lo stesso nome.
Map<DateTime, String> italianHolidays(int year) {
  final easter = easterSunday(year);
  return {
    DateTime(year, 1, 1): 'Capodanno',
    DateTime(year, 1, 6): 'Epifania',
    DateTime(easter.year, easter.month, easter.day + 1): 'Pasquetta',
    DateTime(year, 4, 25): '25 Aprile',
    DateTime(year, 5, 1): 'Primo Maggio',
    DateTime(year, 6, 2): '2 Giugno',
    DateTime(year, 8, 15): 'Ferragosto',
    DateTime(year, 10, 4): 'San Francesco',
    DateTime(year, 11, 1): 'Ognissanti',
    DateTime(year, 12, 8): 'Immacolata',
    DateTime(year, 12, 24): 'Natale',
    DateTime(year, 12, 25): 'Natale',
    DateTime(year, 12, 26): 'Natale',
    DateTime(year, 12, 31): 'Capodanno',
  };
}

/// La domenica di Pasqua (calendario gregoriano, algoritmo di Gauss-Butcher).
DateTime easterSunday(int year) {
  final a = year % 19, b = year ~/ 100, c = year % 100;
  final d = b ~/ 4, e = b % 4, f = (b + 8) ~/ 25, g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4, k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final n = h + l - 7 * m + 114;
  return DateTime(year, n ~/ 31, n % 31 + 1);
}

/// Una festa vicina su cui il Direttivo non ha ancora deciso.
typedef HolidayStop = ({String name, DateTime from, DateTime to});

/// Quanti giorni prima l'app chiede al Direttivo se si gioca durante una festa.
const holidayNotice = 10;

/// Le feste dei prossimi [holidayNotice] giorni che cadono in una serata (dal lunedì al
/// venerdì), senza una pausa né un evento in calendario: il Direttivo deve dire se si
/// gioca. I giorni di fila della stessa festa stanno insieme.
List<HolidayStop> holidaysToDecide({
  required DateTime today,
  required Iterable<ClubBreak> breaks,
  required Iterable<ClubEvent> events,
}) {
  final stops = <HolidayStop>[];
  for (var i = 0; i < holidayNotice; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    final name = italianHolidays(day.year)[day];
    if (name == null || day.weekday > DateTime.friday) continue;
    if (breakOn(breaks, day, {...Team.values}) != null) continue;
    final planned = events.any(
      (e) =>
          e.type != EventType.riunione &&
          e.startsAt.year == day.year &&
          e.startsAt.month == day.month &&
          e.startsAt.day == day.day,
    );
    if (planned) continue;
    final last = stops.lastOrNull;
    final yesterday = DateTime(day.year, day.month, day.day - 1);
    if (last != null && last.name == name && last.to == yesterday) {
      stops.last = (name: name, from: last.from, to: day);
    } else {
      stops.add((name: name, from: day, to: day));
    }
  }
  return stops;
}

// ------------------------------------------------------------------ dati

abstract class BreaksRepository {
  /// Le pause, dalla prima all'ultima, aggiornate in tempo reale.
  Stream<List<ClubBreak>> watchAll();

  /// Crea la pausa se [ClubBreak.id] è vuoto, altrimenti la aggiorna.
  Future<void> save(ClubBreak b);
  Future<void> delete(String id);
}

final breaksRepositoryProvider = Provider<BreaksRepository>(
  (ref) => AppConfig.isDemo ? DemoBreaksRepository() : _SupabaseBreaks(ref),
);

final _breaksStreamProvider = StreamProvider<List<ClubBreak>>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return Stream.value(const []);
  return ref.watch(breaksRepositoryProvider).watchAll();
});

/// Le pause del club; null finché non arrivano. Se non si riescono a leggere (server non
/// ancora aggiornato) l'app continua come senza pause.
final clubBreaksProvider = Provider<List<ClubBreak>?>((ref) {
  final breaks = ref.watch(_breaksStreamProvider);
  return breaks.value ?? (breaks.hasError ? const [] : null);
});

List<ClubBreak> _sorted(Iterable<ClubBreak> breaks) =>
    breaks.toList()..sort((a, b) => a.startsOn.compareTo(b.startsOn));

class _SupabaseBreaks implements BreaksRepository {
  _SupabaseBreaks(this._ref);
  final Ref _ref;

  @override
  Stream<List<ClubBreak>> watchAll() => _ref
      .read(supabaseProvider)
      .from('club_breaks')
      .stream(primaryKey: ['id'])
      .order('starts_on', ascending: false)
      .map((rows) => _sorted(rows.map(ClubBreak.fromMap)));

  @override
  Future<void> save(ClubBreak b) => _guard(() async {
    final table = _ref.read(supabaseProvider).from('club_breaks');
    if (b.id.isEmpty) {
      await table.insert(b.toMap());
    } else {
      final saved = await table.update(b.toMap()).eq('id', b.id).select('id');
      if (saved.isEmpty) {
        throw const AppError('Questa pausa è stata appena tolta da un altro.');
      }
    }
  });

  @override
  Future<void> delete(String id) => _guard(
    () => _ref.read(supabaseProvider).from('club_breaks').delete().eq('id', id),
  );

  Future<void> _guard(Future<void> Function() run) async {
    try {
      await run();
    } on PostgrestException catch (e) {
      // Database prima della migrazione 0045: la tabella non c'è ancora.
      if (e.code == 'PGRST205' || e.code == '42P01') {
        throw const AppError(
          'Le pause si potranno usare quando il server del club sarà aggiornato.',
        );
      }
      rethrow;
    }
  }
}

/// Pause in memoria (modalità demo e test).
class DemoBreaksRepository implements BreaksRepository {
  DemoBreaksRepository([Iterable<ClubBreak> initial = const []])
    : _breaks = [...initial];

  final List<ClubBreak> _breaks;
  final _controller = StreamController<List<ClubBreak>>.broadcast();
  var _nextId = 1;

  @override
  Stream<List<ClubBreak>> watchAll() async* {
    yield _sorted(_breaks);
    yield* _controller.stream;
  }

  @override
  Future<void> save(ClubBreak b) async {
    _breaks.removeWhere((x) => x.id == b.id && b.id.isNotEmpty);
    _breaks.add(b.id.isEmpty ? b.withId('p${_nextId++}') : b);
    _controller.add(_sorted(_breaks));
  }

  @override
  Future<void> delete(String id) async {
    _breaks.removeWhere((x) => x.id == id);
    _controller.add(_sorted(_breaks));
  }
}
