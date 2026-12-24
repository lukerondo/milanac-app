import '../../core/teams.dart';
import '../presenze/evening.dart' show matchHeadline;
import '../tornei/tournaments_repository.dart';
import 'club_event.dart';

/// Una partita in calendario ha solo un titolo, "FVPA Serie B – 3ª giornata vs Real Prova":
/// tutta l'app e il server lo leggono così ([matchHeadline]). Il modulo lo compone da
/// questi tre campi, così l'avversario c'è sempre.
class MatchTitle {
  const MatchTitle({
    this.tournament = '',
    this.matchday = '',
    this.opponent = '',
  });

  /// I campi riletti dal titolo di [e]. null se è scritto in un altro modo (senza "vs", o
  /// un'amichevole con un nome suo): allora il titolo si lascia com'è.
  static MatchTitle? of(ClubEvent e) {
    final headline = matchHeadline(e, Team.milanac);
    final opponent = headline.opponent;
    if (opponent == null) return null;
    final before = headline.detail ?? '';
    if (before.toLowerCase() == e.type.label.toLowerCase()) {
      return MatchTitle(opponent: opponent);
    }
    if (e.type == EventType.amichevole) return null;
    final parts = RegExp(r'^(.+)\s+[–—-]\s+(.+)$').firstMatch(before);
    if (parts != null) {
      return MatchTitle(
        tournament: parts.group(1)!.trim(),
        matchday: parts.group(2)!.trim(),
        opponent: opponent,
      );
    }
    return _matchday.hasMatch(before)
        ? MatchTitle(matchday: before, opponent: opponent)
        : MatchTitle(tournament: before, opponent: opponent);
  }

  static final _matchday = RegExp(
    r'giornata|turno|finale|quarti|ottavi|girone|andata|ritorno|spareggio|^\d',
    caseSensitive: false,
  );

  final String tournament, matchday, opponent;

  /// Il titolo da salvare. Un'amichevole non ha torneo né giornata; "4" da solo è la
  /// 4ª giornata.
  String compose(EventType type) {
    final before = [
      if (type != EventType.amichevole) ...[
        tournament,
        matchday.trim().replaceFirstMapped(
          RegExp(r'^(\d{1,2})[ª°]?$'),
          (m) => '${m[1]}ª giornata',
        ),
      ],
    ].map(clean).where((s) => s.isNotEmpty).join(' – ');
    return '${before.isEmpty ? type.label : before} vs ${clean(opponent)}';
  }

  /// La partita dopo, nello stesso torneo: la giornata seguente, contro un'altra squadra.
  MatchTitle get next {
    final n = RegExp(r'^(\d+)ª giornata$').firstMatch(matchday)?.group(1);
    return MatchTitle(
      tournament: tournament,
      matchday: n == null ? '' : '${int.parse(n) + 1}ª giornata',
    );
  }

  static String clean(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// Il torneo nominato all'inizio di [text] ("FVPA Serie B – 3ª giornata"), o null.
Tournament? tournamentIn(String text, Iterable<Tournament> tournaments) {
  final named = [
    for (final t in tournaments)
      if (RegExp(
        '^${RegExp.escape(t.name.trim())}(?![\\p{L}\\p{N}])',
        caseSensitive: false,
        unicode: true,
      ).hasMatch(text.trim()))
        t,
  ]..sort((a, b) => b.name.length.compareTo(a.name.length));
  return named.firstOrNull;
}
