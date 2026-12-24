import '../../core/auth/profile.dart' show ClubRole;
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../albo_doro/trophy.dart' show currentSeasonLabel;
import '../carta/card_stats.dart';
import '../carte/special_cards_repository.dart';
import '../rosa/member.dart';
import 'match.dart';

/// Un giocatore in una classifica: a pari numero la posizione è la stessa.
class SeasonRow {
  const SeasonRow(this.member, this.rank, this.value, this.note);
  final Member member;
  final int rank;
  final int value;

  /// Da dove viene il numero: "in 5 partite", "2 nero/oro · 1 blu".
  final String note;
}

/// Le classifiche della stagione in corso (da luglio, come nell'Albo d'oro) con i filtri dei
/// Risultati: marcatori, porte inviolate e carte speciali di chi è in rosa. Gli assist non ci
/// sono: nessuno li scrive.
class SeasonTable {
  SeasonTable({
    required Iterable<ClubMatch> matches,
    required this.cards,
    required this.roster,
    required DateTime now,
    this.team,
    this.kind,
  }) : season = currentSeasonLabel(italianClock(now)) {
    this.matches = [
      for (final m in matches)
        if (m.outcome != MatchOutcome.daGiocare &&
            currentSeasonLabel(m.playedAt) == season &&
            (team == null || m.team == team) &&
            (kind == null || m.kind == kind))
          m,
    ];
  }

  /// "2026/27".
  final String season;
  final Team? team;
  final MatchKind? kind;
  final Iterable<SpecialCard> cards;

  /// Tutta la rosa: un gol resta di chi l'ha segnato anche se ha cambiato nome o squadra.
  final Iterable<Member> roster;

  /// Le partite giocate che contano.
  late final List<ClubMatch> matches;

  late final List<SeasonRow> goals = () {
    final goals = <String, int>{}, matchesScored = <String, int>{};
    for (final m in matches) {
      for (final MapEntry(key: id, value: n) in matchGoals(m, roster).entries) {
        goals[id] = (goals[id] ?? 0) + n;
        matchesScored[id] = (matchesScored[id] ?? 0) + 1;
      }
    }
    return _ranked(goals, (id) => 'in ${_matches(matchesScored[id]!)}');
  }();

  /// Il portiere scritto nella partita, con zero gol subiti.
  late final List<SeasonRow> cleanSheets = () {
    final clean = <String, int>{}, inGoal = <String, int>{};
    for (final m in matches) {
      final id = m.goalkeeperId;
      if (id == null) continue;
      inGoal[id] = (inGoal[id] ?? 0) + 1;
      if (m.goalsAgainst == 0) clean[id] = (clean[id] ?? 0) + 1;
    }
    return _ranked(clean, (id) => 'su ${_matches(inGoal[id]!)} in porta');
  }();

  late final List<SeasonRow> specialCards = () {
    final played = {for (final m in matches) m.id};
    final black = <String, int>{}, blue = <String, int>{};
    for (final c in cards) {
      // Senza la partita (cancellata) vale la data della carta; di che tipo era non si sa più.
      final counts = c.matchId == null
          ? kind == null &&
                (team == null || c.team == team) &&
                currentSeasonLabel(italianClock(c.startsAt)) == season
          : played.contains(c.matchId);
      if (!counts) continue;
      final of = c.isBlue ? blue : black;
      of[c.playerId] = (of[c.playerId] ?? 0) + 1;
    }
    return _ranked(
      {
        for (final id in {...black.keys, ...blue.keys})
          id: (black[id] ?? 0) + (blue[id] ?? 0),
      },
      (id) => [
        if (black[id] case final n?) '$n nero/oro',
        if (blue[id] case final n?) '$n blu',
      ].join(' · '),
    );
  }();

  static String _matches(int n) => n == 1 ? '1 partita' : '$n partite';

  List<SeasonRow> _ranked(
    Map<String, int> values,
    String Function(String id) note,
  ) {
    final rows =
        [
          for (final m in roster)
            if (m.active && m.role != ClubRole.pending)
              if (values[m.id] case final n?) (m, n),
        ]..sort(
          (a, b) => a.$2 != b.$2
              ? b.$2 - a.$2
              : a.$1.displayName.toLowerCase().compareTo(
                  b.$1.displayName.toLowerCase(),
                ),
        );
    return [
      for (final (m, n) in rows)
        SeasonRow(m, 1 + rows.indexWhere((r) => r.$2 == n), n, note(m.id)),
    ];
  }
}
