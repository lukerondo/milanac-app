import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart'
    show AppLifecycleListener, ImageProvider, MemoryImage, NetworkImage;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/auth/providers.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/teams.dart';

const tournamentsBucket = 'tournaments';

/// Solo demo: foto dei tornei tenute in memoria (percorso → contenuto).
final demoTournamentPhotos = <String, Uint8List>{};

enum TournamentStatus {
  iscrizioni('Iscrizioni aperte'),
  inCorso('In corso'),
  concluso('Concluso');

  const TournamentStatus(this.label);
  final String label;

  /// Nome nel database (in_corso).
  String get db => this == inCorso ? 'in_corso' : name;

  static TournamentStatus parse(Object? v) =>
      values.firstWhere((s) => s.db == v, orElse: () => inCorso);
}

/// Torneo a cui partecipa una squadra del club (tabella `tournaments`).
class Tournament {
  const Tournament({
    required this.id,
    required this.name,
    this.organizer,
    this.url,
    this.team = Team.milanac,
    this.status = TournamentStatus.inCorso,
    this.startsOn,
    this.endsOn,
    this.notes,
    this.imagePath,
  });

  final String id;
  final String name;
  final String? organizer;
  final String? url;
  final Team team;
  final TournamentStatus status;
  final DateTime? startsOn;
  final DateTime? endsOn;
  final String? notes;

  /// Foto o logo nel bucket "tornei" (cartella = id del torneo).
  final String? imagePath;

  factory Tournament.fromMap(Map<String, dynamic> m) {
    DateTime? date(Object? v) => v == null ? null : DateTime.parse(v as String);
    return Tournament(
      id: m['id'] as String,
      name: m['name'] as String,
      organizer: m['organizer'] as String?,
      url: m['url'] as String?,
      team: Team.parse(m['team']) ?? Team.milanac,
      status: TournamentStatus.parse(m['status']),
      startsOn: date(m['starts_on']),
      endsOn: date(m['ends_on']),
      notes: m['notes'] as String?,
      imagePath: m['image_path'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    String? day(DateTime? d) => d?.toIso8601String().substring(0, 10);
    return {
      'name': name,
      'organizer': organizer,
      'url': url,
      'team': team.name,
      'status': status.db,
      'starts_on': day(startsOn),
      'ends_on': day(endsOn),
      'notes': notes,
      'image_path': imagePath,
    };
  }
}

/// Riga della classifica: punti e partite giocate si calcolano da V/N/P.
class StandingRow {
  const StandingRow({
    required this.teamName,
    this.won = 0,
    this.drawn = 0,
    this.lost = 0,
    this.goalsFor = 0,
    this.goalsAgainst = 0,
    this.isUs = false,
  });

  final String teamName;
  final int won, drawn, lost, goalsFor, goalsAgainst;

  /// La riga della nostra squadra (evidenziata).
  final bool isUs;

  int get played => won + drawn + lost;
  int get points => won * 3 + drawn;
  int get goalDiff => goalsFor - goalsAgainst;

  StandingRow copyWith({required bool isUs}) => StandingRow(
    teamName: teamName,
    won: won,
    drawn: drawn,
    lost: lost,
    goalsFor: goalsFor,
    goalsAgainst: goalsAgainst,
    isUs: isUs,
  );

  factory StandingRow.fromMap(Map<String, dynamic> m) {
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    return StandingRow(
      teamName: m['team_name'] as String,
      won: n('won'),
      drawn: n('drawn'),
      lost: n('lost'),
      goalsFor: n('goals_for'),
      goalsAgainst: n('goals_against'),
      isUs: (m['is_us'] as bool?) ?? false,
    );
  }

  /// La riga come la vuole `save_standings`.
  Map<String, dynamic> toJson() => {
    'team_name': teamName,
    'won': won,
    'drawn': drawn,
    'lost': lost,
    'goals_for': goalsFor,
    'goals_against': goalsAgainst,
    'is_us': isUs,
  };

  Map<String, dynamic> toMap(String tournamentId) => {
    'tournament_id': tournamentId,
    ...toJson(),
  };
}

/// Classifica ordinata: punti, differenza reti, gol fatti, nome.
List<StandingRow> sortStandings(Iterable<StandingRow> rows) =>
    rows.toList()..sort((a, b) {
      for (final c in [
        b.points - a.points,
        b.goalDiff - a.goalDiff,
        b.goalsFor - a.goalsFor,
      ]) {
        if (c != 0) return c;
      }
      return a.teamName.compareTo(b.teamName);
    });

abstract class TournamentsRepository {
  Stream<List<Tournament>> watchAll();

  /// Crea (id vuoto) o aggiorna; restituisce l'id.
  Future<String> save(Tournament t);
  Future<void> delete(String id);
  Future<List<StandingRow>> standings(String tournamentId);

  /// Sostituisce l'intera classifica del torneo.
  Future<void> saveStandings(String tournamentId, List<StandingRow> rows);

  /// Carica la foto (o il logo) del torneo e la collega; restituisce il percorso.
  /// [replacing] è la foto di prima: si toglie dallo storage solo a torneo aggiornato.
  Future<String> uploadImage(
    String tournamentId,
    Uint8List bytes, {
    String? replacing,
  });

  /// URL temporaneo della foto (null in demo: si usa la copia in memoria).
  Future<String?> imageUrl(String path);
}

/// Immagine del torneo: dalla memoria (demo) o dal bucket privato. L'URL firmato vale
/// 7 giorni: si riusa per 6, poi (quando nessuno lo mostra più) se ne chiede uno nuovo.
final tournamentImageProvider = FutureProvider.autoDispose
    .family<ImageProvider?, String>((ref, path) async {
      final local = demoTournamentPhotos[path];
      if (local != null) return MemoryImage(local);
      final keep = ref.keepAlive();
      final timer = Timer(const Duration(days: 6), keep.close);
      ref.onDispose(timer.cancel);
      try {
        final url = await ref
            .watch(tournamentsRepositoryProvider)
            .imageUrl(path);
        return url == null || url.isEmpty ? null : NetworkImage(url);
      } catch (_) {
        keep.close(); // un errore non resta in memoria
        rethrow;
      }
    });

final tournamentsRepositoryProvider = Provider<TournamentsRepository>((ref) {
  if (AppConfig.isDemo) return DemoTournamentsRepository();
  return SupabaseTournamentsRepository(ref);
});

final tournamentsProvider = StreamProvider<List<Tournament>>((ref) {
  // Al cambio di account si ricarica con i permessi del nuovo utente.
  ref.watch(currentUserIdProvider);
  return ref.watch(tournamentsRepositoryProvider).watchAll();
});

/// La classifica di un torneo. Non arriva in tempo reale (la aggiorna il Direttivo da un
/// altro telefono): si rilegge a ogni apertura dei Tornei o del torneo (rilascio
/// automatico, vedi anche TournamentPage), al ritorno in primo piano e trascinando in giù.
final standingsProvider = FutureProvider.autoDispose
    .family<List<StandingRow>, String>((ref, id) async {
      ref.watch(currentUserIdProvider);
      final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
      ref.onDispose(lifecycle.dispose);
      return sortStandings(
        await ref.watch(tournamentsRepositoryProvider).standings(id),
      );
    });

class SupabaseTournamentsRepository implements TournamentsRepository {
  SupabaseTournamentsRepository(this._ref);
  final Ref _ref;

  SupabaseClient get _client => _ref.read(supabaseProvider);

  @override
  Stream<List<Tournament>> watchAll() => _client
      .from('tournaments')
      .stream(primaryKey: ['id'])
      .order('created_at', ascending: false)
      .map((rows) => rows.map(Tournament.fromMap).toList());

  @override
  Future<String> save(Tournament t) async {
    if (t.id.isEmpty) {
      final row = await _client
          .from('tournaments')
          .insert(t.toMap())
          .select('id')
          .single();
      return row['id'] as String;
    }
    await _client.from('tournaments').update(t.toMap()).eq('id', t.id);
    return t.id;
  }

  @override
  Future<void> delete(String id) async {
    await _client.from('tournaments').delete().eq('id', id);
  }

  @override
  Future<List<StandingRow>> standings(String tournamentId) async {
    final rows = await _client
        .from('tournament_standings')
        .select()
        .eq('tournament_id', tournamentId);
    return rows.map(StandingRow.fromMap).toList();
  }

  /// Tutta la classifica in una transazione (`save_standings`): se la rete cade a metà
  /// resta quella di prima, senza righe doppie.
  @override
  Future<void> saveStandings(
    String tournamentId,
    List<StandingRow> rows,
  ) async {
    try {
      await _client.rpc(
        'save_standings',
        params: {
          'p_tournament': tournamentId,
          'p_rows': [for (final r in rows) r.toJson()],
        },
      );
    } catch (e) {
      if (!isMissingFunction(e)) rethrow;
      // Database senza save_standings (migrazione non ancora applicata): come prima.
      await _saveStandingsInSteps(tournamentId, rows);
    }
  }

  /// La strada di prima: le righe nuove, poi via le vecchie (se la rete cade a metà la
  /// classifica non resta vuota, al massimo per un attimo doppia).
  Future<void> _saveStandingsInSteps(
    String tournamentId,
    List<StandingRow> rows,
  ) async {
    final table = _client.from('tournament_standings');
    final inserted = rows.isEmpty
        ? const <Map<String, dynamic>>[]
        : await table
              .insert([for (final r in rows) r.toMap(tournamentId)])
              .select('id');
    final keep = [for (final r in inserted) r['id']];
    var old = table.delete().eq('tournament_id', tournamentId);
    if (keep.isNotEmpty) old = old.not('id', 'in', keep);
    await old;
  }

  @override
  Future<String> uploadImage(
    String tournamentId,
    Uint8List bytes, {
    String? replacing,
  }) async {
    final path =
        '$tournamentId/foto_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await _client.storage
        .from(tournamentsBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    try {
      await _client
          .from('tournaments')
          .update({'image_path': path})
          .eq('id', tournamentId);
    } on PostgrestException {
      // Il torneo non è cambiato: la foto nuova resterebbe orfana. (Con la rete caduta
      // non si sa se l'ha presa, e il file resta.)
      await _removeQuietly(path);
      rethrow;
    }
    // Solo ora che il torneo punta alla foto nuova si toglie quella di prima.
    if (replacing != null && replacing != path) await _removeQuietly(replacing);
    return path;
  }

  /// Un file in meno nello storage; se non riesce resta un file orfano, non un errore.
  Future<void> _removeQuietly(String path) async {
    try {
      await _client.storage.from(tournamentsBucket).remove([path]);
    } catch (_) {}
  }

  @override
  Future<String?> imageUrl(String path) => _client.storage
      .from(tournamentsBucket)
      .createSignedUrl(path, 7 * 24 * 3600);
}

class DemoTournamentsRepository implements TournamentsRepository {
  final _tournaments = <Tournament>[
    Tournament(
      id: 'tr1',
      name: 'FVPA Serie B',
      organizer: 'FVPA',
      url: 'https://www.fvpa.it/',
      startsOn: DateTime(2026, 9, 15),
    ),
    const Tournament(
      id: 'tr2',
      name: 'Coppa Riserve',
      organizer: 'Torneo amatoriale',
      team: Team.futuro,
      status: TournamentStatus.iscrizioni,
    ),
  ];
  final _standings = <String, List<StandingRow>>{
    'tr1': const [
      StandingRow(
        teamName: 'Dinamo Pixel',
        won: 2,
        lost: 1,
        goalsFor: 6,
        goalsAgainst: 4,
      ),
      StandingRow(
        teamName: 'MILANAC',
        won: 2,
        drawn: 1,
        goalsFor: 7,
        goalsAgainst: 3,
        isUs: true,
      ),
      StandingRow(
        teamName: 'Sporting Joypad',
        won: 1,
        drawn: 1,
        lost: 1,
        goalsFor: 4,
        goalsAgainst: 4,
      ),
    ],
  };
  final _changes = StreamController<void>.broadcast();
  var _next = 10;
  var _photos = 1;

  @override
  Stream<List<Tournament>> watchAll() async* {
    yield List.of(_tournaments);
    yield* _changes.stream.map((_) => List.of(_tournaments));
  }

  @override
  Future<String> save(Tournament t) async {
    final id = t.id.isEmpty ? 'tr${_next++}' : t.id;
    final saved = Tournament(
      id: id,
      name: t.name,
      organizer: t.organizer,
      url: t.url,
      team: t.team,
      status: t.status,
      startsOn: t.startsOn,
      endsOn: t.endsOn,
      notes: t.notes,
      imagePath: t.imagePath,
    );
    final i = _tournaments.indexWhere((x) => x.id == id);
    i >= 0 ? _tournaments[i] = saved : _tournaments.insert(0, saved);
    _changes.add(null);
    return id;
  }

  @override
  Future<void> delete(String id) async {
    _tournaments.removeWhere((t) => t.id == id);
    _standings.remove(id);
    _changes.add(null);
  }

  @override
  Future<List<StandingRow>> standings(String id) async =>
      List.of(_standings[id] ?? const []);

  @override
  Future<void> saveStandings(String id, List<StandingRow> rows) async =>
      _standings[id] = List.of(rows);

  /// Come sul server: ogni foto ha un nome nuovo e quella di prima si toglie solo
  /// quando il torneo punta alla nuova.
  @override
  Future<String> uploadImage(
    String tournamentId,
    Uint8List bytes, {
    String? replacing,
  }) async {
    final path = '$tournamentId/foto_${_photos++}.jpg';
    demoTournamentPhotos[path] = bytes;
    final i = _tournaments.indexWhere((x) => x.id == tournamentId);
    if (i < 0) {
      demoTournamentPhotos.remove(path);
      throw const AppError('Torneo non trovato.');
    }
    final t = _tournaments[i];
    _tournaments[i] = Tournament(
      id: t.id,
      name: t.name,
      organizer: t.organizer,
      url: t.url,
      team: t.team,
      status: t.status,
      startsOn: t.startsOn,
      endsOn: t.endsOn,
      notes: t.notes,
      imagePath: path,
    );
    _changes.add(null);
    if (replacing != null) demoTournamentPhotos.remove(replacing);
    return path;
  }

  @override
  Future<String?> imageUrl(String path) async => null;
}
