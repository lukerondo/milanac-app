import '../../core/auth/profile.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../presenze/attendance.dart';
import '../risultati/match.dart';
import '../rosa/member.dart';

/// Le sei statistiche della carta, calcolate dai dati del club.
class CardStats {
  const CardStats({
    required this.presence,
    required this.punctuality,
    required this.nights,
    required this.goals,
    required this.months,
    required this.winRate,
  });

  /// % di serate presenti (anche in ritardo) negli ultimi 60 giorni; null se non ne ha
  /// ancora avuta una.
  final int? presence;

  /// % di presenze puntuali (non in ritardo); null se non ha mai risposto "ci sono".
  final int? punctuality;

  /// Serate in cui c'era, ultimi 60 giorni.
  final int nights;

  /// Gol segnati con il club, anche con un altro nome o un'altra squadra ([goalsOf]).
  final int goals;

  /// Mesi nel club.
  final int months;

  /// % di vittorie delle sue squadre; null se non ci sono partite giocate.
  final int? winRate;

  /// [roster]: tutta la rosa, per riconoscere i marcatori come fa il server
  /// (omonimi compresi).
  static CardStats of(
    Member m, {
    required List<AttendanceEntry> attendance,
    required List<ClubMatch> matches,
    required List<Member> roster,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    // Le risposte date in anticipo per i giorni che devono ancora venire non
    // contano: solo fino a oggi in ora italiana, come sul server.
    final mine = historyOf(m.id, attendance, italianDay(today));
    final stats = AttendanceStats(mine);
    final came = stats.present + stats.late;
    final months =
        (today.year - m.joinedAt.year) * 12 + today.month - m.joinedAt.month;
    final played = matches
        .where(
          (x) =>
              m.teams.contains(x.team) && x.outcome != MatchOutcome.daGiocare,
        )
        .toList();
    final record = MatchRecord(played);
    return CardStats(
      presence: stats.total == 0 ? null : stats.percent,
      punctuality: came == 0 ? null : (stats.present / came * 100).round(),
      nights: came,
      goals: goalsOf(m, matches, roster),
      months: months < 0 ? 0 : months,
      winRate: record.played == 0
          ? null
          : (record.wins / record.played * 100).round(),
    );
  }
}

/// I giocatori della squadra della partita (attivi, non in attesa): tra loro si cercano i
/// nomi scritti nei marcatori, come fa il server.
List<Member> matchPlayers(Iterable<Member> roster, ClubMatch match) =>
    teamPlayers(roster, match.team);

/// Chi gioca adesso in [team] (attivi, non in attesa).
List<Member> teamPlayers(Iterable<Member> roster, Team team) => [
  for (final m in roster)
    if (m.active && m.role != ClubRole.pending && m.teams.contains(team)) m,
];

/// Gol di [m] nelle partite giocate: vale chi ha segnato allora, qualunque nome o squadra
/// abbia adesso (vedi [ClubMatch.scorerIds]).
int goalsOf(Member m, Iterable<ClubMatch> matches, Iterable<Member> roster) {
  var total = 0;
  for (final x in matches) {
    if (x.outcome == MatchOutcome.daGiocare) continue;
    total += matchGoals(x, roster)[m.id] ?? 0;
  }
  return total;
}

/// Gol per giocatore (id → gol) in una partita, tra i membri di [roster].
Map<String, int> matchGoals(ClubMatch match, Iterable<Member> roster) =>
    _goals(match.scorers, _finderFor(match, roster));

/// Gol per giocatore (id → gol) in un elenco marcatori scritto a mano, es.
/// "Rossi 2, Neri" o "Rossi (2), Diavolo_9 x2", come la funzione `scorer_goals` del
/// database: ogni nome vale per un solo giocatore tra [players] (vedi [findScorer]).
Map<String, int> scorerGoals(String? scorers, Iterable<Member> players) =>
    _goals(scorers, (name) => findScorer(name, players));

/// Gol di [m] in un elenco marcatori, cercando tra [players] (di solito la squadra;
/// senza, solo [m]).
int goalsIn(String? scorers, Member m, [Iterable<Member>? players]) =>
    scorerGoals(scorers, players ?? [m])[m.id] ?? 0;

/// I marcatori di una partita da mostrare, nell'ordine in cui sono scritti: nome, gol
/// e giocatore (null se il nome non è di nessuno in [roster]). Chi ha cambiato nome compare
/// con quello di oggi; lo stesso giocatore scritto due volte diventa una riga sola.
List<(String, int, Member?)> scorerLines(
  ClubMatch match,
  Iterable<Member> roster,
) {
  final find = _finderFor(match, roster);
  final lines = <(String, int, Member?)>[];
  for (final (name, count) in scorerItems(match.scorers)) {
    final member = find(name);
    final shown = member?.displayName ?? name;
    final i = lines.indexWhere(
      (l) => member != null
          ? l.$3?.id == member.id
          : l.$3 == null && l.$1 == shown,
    );
    if (i < 0) {
      lines.add((shown, count, member));
    } else {
      lines[i] = (shown, lines[i].$2 + count, member);
    }
  }
  return lines;
}

/// Il giocatore di un nome scritto nei marcatori o nella cronaca di [match], o null.
Member? scorerMember(
  String written,
  ClubMatch match,
  Iterable<Member> roster,
) => _finderFor(match, roster)(written);

/// I nomi dei marcatori che non sono di nessuno e che il Direttivo non ha confermato come
/// ospiti: i loro gol non contano, vanno corretti.
List<String> unknownScorers(ClubMatch match, Iterable<Member> roster) {
  final ids = match.scorerIds ?? const {};
  final find = _finderFor(match, roster);
  return [
    for (final (name, _) in scorerItems(match.scorers))
      if (!isOwnGoal(name) &&
          !ids.containsKey(scorerKey(name)) &&
          find(name) == null)
        name,
  ];
}

/// Di chi è ogni nome scritto, da salvare con la partita (come `resolve_scorers` sul
/// server): quelli già in [known] restano di quel giocatore (o di un ospite: null), gli
/// altri si cercano tra [players]. Mancano i nomi non riconosciuti.
Map<String, String?> resolveScorers(
  String? scorers,
  Iterable<Member> players, {
  Map<String, String?> known = const {},
}) {
  final ids = <String, String?>{};
  for (final (name, _) in scorerItems(scorers)) {
    final key = scorerKey(name);
    if (known.containsKey(key)) {
      ids[key] = known[key];
    } else if (findScorer(name, players) case final m?) {
      ids[key] = m.id;
    }
  }
  return ids;
}

/// Il giocatore di un nome tra [players], cercato prima per nome sulla carta, poi per
/// cognome, poi per gamertag; null se non c'è o se allo stesso livello corrispondono due
/// giocatori (omonimi).
Member? findScorer(String name, Iterable<Member> players) {
  final key = scorerKey(name);
  final levels = <String? Function(Member)>[
    (p) => scorerKey(p.displayName),
    (p) => scorerKey(p.displayName).split(' ').last,
    (p) => p.gamertag?.trim().toLowerCase(),
  ];
  for (final level in levels) {
    final found = {
      for (final p in players)
        if (level(p) == key) p.id: p,
    };
    if (found.isNotEmpty) {
      return found.length == 1 ? found.values.single : null;
    }
  }
  return null;
}

/// Un autogol conta per il risultato, ma non è di nessuno.
bool isOwnGoal(String name) =>
    RegExp(r'^auto(gol|rete)\b').hasMatch(scorerKey(name));

/// Un nome scritto nei marcatori come si confronta: minuscolo, spazi singoli. È la chiave
/// di [ClubMatch.scorerIds].
String scorerKey(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Come scrivere [m] nei marcatori perché sia lui e nessun altro tra [players]: il nome
/// sulla carta; con un omonimo il gamertag o il numero di maglia.
String scorerName(Member m, Iterable<Member> players) {
  String clean(String s) =>
      s.replaceAll(RegExp(r'[,;\s]+'), ' ').trim(); // la virgola separa i nomi
  // Può non essere della squadra: chi gioca una sera in prestito.
  final among = [...players.where((x) => x.id != m.id), m];
  for (final name in [m.displayName, ?m.gamertag].map(clean)) {
    if (findScorer(name, among) == m) return name;
  }
  return '${clean(m.displayName)} #${m.shirtNumber ?? m.id.split('-').first}';
}

/// L'elenco dei marcatori come lo rilegge [scorerItems], da un nome per ogni gol: "Rossi
/// (2), Bianchi". null se nessuno ha segnato.
String? writeScorers(Iterable<String> perGoal) {
  final goals = <String, int>{};
  for (final name in perGoal) {
    goals.update(name, (g) => g + 1, ifAbsent: () => 1);
  }
  if (goals.isEmpty) return null;
  return [
    for (final MapEntry(key: name, value: count) in goals.entries)
      // "Alex 10" da solo si leggerebbe "dieci gol di Alex".
      count == 1 && scorerItems(name).firstOrNull == (name, 1)
          ? name
          : '$name ($count)',
  ].join(', ');
}

/// Un nome per ogni gol, nell'ordine dei marcatori ("Rossi (2), Bianchi" → Rossi, Rossi,
/// Bianchi): le righe dei minuti nell'editor della partita.
List<String> scorerPerGoal(String? scorers) => [
  for (final (name, count) in scorerItems(scorers))
    for (var i = 0; i < count.clamp(0, 40); i++) name,
];

final _scorerItem = RegExp(
  r'^(.*?)(?:\s*[x×(]\s*(\d+)\s*\)?|\s+(\d+))?\s*$',
  caseSensitive: false,
);

/// Ogni voce dell'elenco marcatori: il nome com'è scritto e i gol.
Iterable<(String, int)> scorerItems(String? scorers) sync* {
  for (final raw in (scorers ?? '').split(RegExp(r'[,;\n]'))) {
    final match = _scorerItem.firstMatch(raw.trim());
    final name = (match?.group(1) ?? '').trim();
    if (match == null || name.isEmpty) continue;
    yield (name, int.tryParse(match.group(2) ?? match.group(3) ?? '') ?? 1);
  }
}

/// Come si riconoscono i nomi di [match]: con gli id salvati (0048) in tutta la rosa, chi ha
/// cambiato squadra o è uscito dal club compreso (null = un ospite). I nomi rimasti senza id si
/// cercano tra i giocatori di oggi: chi si iscrive all'app dopo la partita ritrova i suoi gol.
Member? Function(String name) _finderFor(
  ClubMatch match,
  Iterable<Member> roster,
) {
  final ids = match.scorerIds ?? const {};
  final members = {for (final m in roster) m.id: m};
  final players = matchPlayers(roster, match);
  return (name) {
    final key = scorerKey(name);
    return ids.containsKey(key) ? members[ids[key]] : findScorer(name, players);
  };
}

Map<String, int> _goals(String? scorers, Member? Function(String name) find) {
  final goals = <String, int>{};
  for (final (name, count) in scorerItems(scorers)) {
    final member = find(name);
    if (member == null) continue;
    goals.update(member.id, (g) => g + count, ifAbsent: () => count);
  }
  return goals;
}

/// L'overall di una carta va da [overallMin] a [overallMax] (lo stesso limite del database).
const overallMin = 40, overallMax = 99;

/// Livello della carta in base all'overall, come le carte di FUT.
enum CardTier {
  vuota('Senza overall'),
  bronzo('Bronzo'),
  argento('Argento'),
  oro('Oro'),
  rossonera('Rossonera');

  const CardTier(this.label);

  /// Nome del livello ("Oro"), per dirlo a parole accanto alla carta.
  final String label;
}

CardTier tierOf(int? overall) => switch (overall) {
  null => CardTier.vuota,
  < 65 => CardTier.bronzo,
  < 75 => CardTier.argento,
  < 85 => CardTier.oro,
  _ => CardTier.rossonera,
};

/// Etichette brevi delle squadre per la carta.
String teamsLabel(Set<Team> teams) =>
    teams.length == 2 ? 'MILANAC · FUTURO' : teams.first.label;
