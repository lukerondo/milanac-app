import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../carta/card_colors.dart';
import '../carta/card_stats.dart';
import '../carta/carta_page.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'player_stats.dart';

/// Livello del badge (colore fisso, come le carte), dal più comune al più raro: i
/// traguardi leggendari sono neri e oro come la carta della settimana.
enum BadgeLevel {
  bronzo(CardColors.bronze),
  argento(CardColors.silver),
  oro(MilanacColors.gold),
  leggenda(CardColors.gold);

  const BadgeLevel(this.color);
  final Color color;
}

/// I numeri da cui dipendono i traguardi.
class AchievementInput {
  const AchievementInput({
    required this.stats,
    required this.goals,
    required this.months,
    required this.overall,
  });
  final PlayerStats stats;
  final int goals;
  final int months;
  final int? overall;
}

class Achievement {
  const Achievement(
    this.id,
    this.title,
    this.description,
    this.icon,
    this.level,
    this.target,
    this.progressOf, {
    this.unit,
  });
  final String id;
  final String title;
  final String description;
  final IconData icon;
  final BadgeLevel level;
  final int target;
  final int Function(AchievementInput) progressOf;

  /// Che cosa si conta (uno, tanti): "gol", "serate". null per i traguardi che non si
  /// raggiungono un passo alla volta (o che dipendono dal Direttivo).
  final (String, String)? unit;
}

const _nights = ('serata', 'serate');
const _goals = ('gol', 'gol');

/// Catalogo dei traguardi, dal più facile al più raro.
final achievements = <Achievement>[
  Achievement(
    'presenze_10',
    'Presenza fissa',
    '10 serate con il club',
    Icons.how_to_reg_rounded,
    BadgeLevel.bronzo,
    10,
    (i) => i.stats.presences,
    unit: _nights,
  ),
  Achievement(
    'gol_1',
    'Primo gol',
    'Il primo gol con la maglia del club',
    Icons.sports_soccer_rounded,
    BadgeLevel.bronzo,
    1,
    (i) => i.goals,
    unit: _goals,
  ),
  Achievement(
    'svizzero',
    'Svizzero',
    'Un mese intero (almeno 8 serate) senza ritardi',
    Icons.schedule_rounded,
    BadgeLevel.argento,
    1,
    (i) => i.stats.cleanMonth ? 1 : 0,
  ),
  Achievement(
    'presenze_50',
    'Colonna del club',
    '50 serate con il club',
    Icons.groups_rounded,
    BadgeLevel.argento,
    50,
    (i) => i.stats.presences,
    unit: _nights,
  ),
  Achievement(
    'gol_10',
    'Bomber',
    '10 gol segnati',
    Icons.local_fire_department_rounded,
    BadgeLevel.oro,
    10,
    (i) => i.goals,
    unit: _goals,
  ),
  Achievement(
    'carta_settimana',
    'Carta della settimana',
    'Premiato dal Direttivo con la carta nero/oro',
    Icons.military_tech_rounded,
    BadgeLevel.oro,
    1,
    (i) => i.stats.neroOro,
  ),
  Achievement(
    'anni_1',
    'Bandiera',
    'Un anno nel club',
    Icons.flag_rounded,
    BadgeLevel.oro,
    12,
    (i) => i.months,
    unit: ('mese', 'mesi'),
  ),
  Achievement(
    'presenze_100',
    'Leggenda della lobby',
    '100 serate con il club',
    Icons.stadium_rounded,
    BadgeLevel.leggenda,
    100,
    (i) => i.stats.presences,
    unit: _nights,
  ),
  Achievement(
    'gol_25',
    'Capocannoniere',
    '25 gol segnati',
    Icons.whatshot_rounded,
    BadgeLevel.leggenda,
    25,
    (i) => i.goals,
    unit: _goals,
  ),
  Achievement(
    'blu_elettrico',
    'Blu elettrico',
    'Tripletta, o tre partite ufficiali di fila senza subire gol',
    Icons.bolt_rounded,
    BadgeLevel.leggenda,
    1,
    (i) => i.stats.blu,
  ),
  Achievement(
    'fuoriclasse',
    'Fuoriclasse',
    'Carta rossonera: overall 85 o più',
    Icons.auto_awesome_rounded,
    BadgeLevel.leggenda,
    85,
    (i) => i.overall ?? 0,
  ),
];

/// Un traguardo con l'avanzamento del giocatore.
class AchievementProgress {
  const AchievementProgress(this.achievement, this.value);
  final Achievement achievement;
  final int value;

  bool get unlocked => value >= achievement.target;
  double get fraction => (value / achievement.target).clamp(0, 1);
}

/// Traguardi di un membro (null finché i dati non sono pronti).
final achievementsProvider =
    Provider.family<List<AchievementProgress>?, String>((ref, memberId) {
      final member = ref
          .watch(rosaProvider)
          .value
          ?.where((m) => m.id == memberId)
          .firstOrNull;
      final card = ref.watch(cardStatsProvider(memberId));
      final stats = ref.watch(playerStatsProvider(memberId)).value;
      if (member == null || card == null || stats == null) return null;
      return progressFor(member, card, stats);
    });

List<AchievementProgress> progressFor(
  Member member,
  CardStats card,
  PlayerStats stats,
) {
  final input = AchievementInput(
    stats: stats,
    goals: card.goals,
    months: card.months,
    overall: member.overall,
  );
  return [
    for (final a in achievements) AchievementProgress(a, a.progressOf(input)),
  ];
}

/// Prima quelli presi, dal più raro; poi quelli da prendere, dal più vicino.
List<AchievementProgress> sortedForShow(List<AchievementProgress> list) => [
  ...list.where((p) => p.unlocked).toList().reversed,
  ...list.where((p) => !p.unlocked).toList()
    ..sort((a, b) => _nearness(b).compareTo(_nearness(a))),
];

/// Quanto è vicino un traguardo che si raggiunge un passo alla volta; gli altri in fondo.
double _nearness(AchievementProgress p) =>
    p.achievement.unit == null ? -1 : p.fraction;

/// "Bomber, mancano 2 gol": il traguardo più vicino tra quelli che si contano. null se
/// sono già presi tutti.
String? nextAchievement(List<AchievementProgress> list) {
  final next = sortedForShow(list).where((p) => !p.unlocked).firstOrNull;
  final unit = next?.achievement.unit;
  if (next == null || unit == null) return null;
  final left = next.achievement.target - next.value;
  return '${next.achievement.title}, '
      '${left == 1 ? 'manca 1 ${unit.$1}' : 'mancano $left ${unit.$2}'}';
}

/// I badge più rari sbloccati (per la carta).
List<Achievement> topBadges(List<AchievementProgress> list, {int max = 3}) {
  final unlocked =
      list.where((p) => p.unlocked).map((p) => p.achievement).toList()
        ..sort((a, b) => b.level.index.compareTo(a.level.index));
  return unlocked.take(max).toList();
}
