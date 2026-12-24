import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme.dart';
import '../../shared/gold_loader.dart';
import '../../shared/ring.dart';
import '../../shared/ui.dart';
import '../carta/card_colors.dart';
import 'achievements.dart';

/// Medaglia tonda di un traguardo: metallo del livello (i leggendari neri e oro). Se è
/// ancora da prendere resta spenta, con un anello che dice a che punto è.
class BadgeIcon extends StatelessWidget {
  const BadgeIcon({
    super.key,
    required this.achievement,
    this.unlocked = true,
    this.fraction = 0,
    this.size = 52,
  });
  final Achievement achievement;
  final bool unlocked;

  /// Quanto manca, da 0 a 1 (solo da prendere).
  final double fraction;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    if (!unlocked) {
      final stroke = size / 13;
      return SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: RingPainter(
            value: fraction,
            stroke: stroke,
            color: p.accentText,
            track: p.border,
          ),
          child: Container(
            margin: EdgeInsets.all(stroke * 1.6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.surfaceHigh,
            ),
            child: Icon(
              achievement.icon,
              size: size * .44,
              color: p.text.withValues(alpha: .45),
            ),
          ),
        ),
      );
    }
    final level = achievement.level;
    final legend = level == BadgeLevel.leggenda;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: legend
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [CardColors.neroOroLight, CardColors.neroOro],
              )
            : RadialGradient(
                colors: [
                  level.color,
                  Color.lerp(level.color, MilanacColors.black, .3)!,
                ],
              ),
        border: Border.all(
          color: legend ? CardColors.gold : level.color,
          width: size / 22,
        ),
        boxShadow: [
          BoxShadow(
            color: level.color.withValues(alpha: .35),
            blurRadius: size / 4,
          ),
        ],
      ),
      child: Icon(
        achievement.icon,
        size: size * .5,
        color: legend ? CardColors.goldText : MilanacColors.ink,
      ),
    );
  }
}

/// Sezione "Traguardi" del profilo: "TRAGUARDI · N DI 11", il prossimo da prendere e le
/// medaglie, prima quelle prese.
class AchievementsGrid extends ConsumerWidget {
  const AchievementsGrid({super.key, required this.memberId});
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(achievementsProvider(memberId));
    if (list == null) {
      return const Padding(padding: EdgeInsets.all(16), child: GoldBar());
    }
    final p = context.pal;
    final unlocked = list.where((p) => p.unlocked).length;
    final next = nextAchievement(list);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'TRAGUARDI · $unlocked DI ${list.length}',
          style: const TextStyle(
            fontFamily: sportFont,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: .9,
          ),
        ),
        if (next != null)
          Text(
            'Il prossimo: $next',
            style: TextStyle(fontSize: 15, color: p.textSecondary),
          ),
        const SizedBox(height: 10),
        AppCard(
          padding: const EdgeInsets.all(8),
          child: LayoutBuilder(
            builder: (context, box) {
              // Con il testo grande due per riga: i nomi non si spezzano.
              final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
              final perRow = large
                  ? 2
                  : (box.maxWidth / 110).floor().clamp(3, 6);
              return Wrap(
                children: [
                  for (final a in sortedForShow(list))
                    SizedBox(
                      width: (box.maxWidth / perRow).floorToDouble(),
                      child: _Medal(progress: a),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Una medaglia con il suo nome; da prendere, anche a che punto è. Un tocco spiega come.
class _Medal extends StatelessWidget {
  const _Medal({required this.progress});
  final AchievementProgress progress;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final a = progress.achievement;
    final on = progress.unlocked;
    final state = on
        ? 'Sbloccato'
        : a.target > 1
        ? '${progress.value.clamp(0, a.target)}/${a.target}'
        : 'Da sbloccare';
    final title = Text(
      a.title,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        height: 1.2,
        color: on ? p.text : p.textSecondary,
      ),
    );
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _details(context, progress),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Column(
            children: [
              BadgeIcon(
                achievement: a,
                unlocked: on,
                fraction: progress.fraction,
                size: 58,
              ),
              const SizedBox(height: 8),
              // Un nome di una parola sola (Capocannoniere) si stringe invece di spezzarsi.
              a.title.contains(' ')
                  ? title
                  : FittedBox(fit: BoxFit.scaleDown, child: title),
              const SizedBox(height: 2),
              Text(state, style: TextStyle(fontSize: 13, color: p.textMuted)),
            ],
          ),
        ),
      ),
    );
  }
}

void _details(BuildContext context, AchievementProgress p) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    icon: Center(
      heightFactor: 1,
      child: BadgeIcon(
        achievement: p.achievement,
        unlocked: p.unlocked,
        fraction: p.fraction,
        size: 72,
      ),
    ),
    title: Text(p.achievement.title),
    content: Text(
      p.unlocked
          ? '${p.achievement.description}.\nSbloccato!'
          : '${p.achievement.description}.\n'
                'Avanzamento: ${p.value.clamp(0, p.achievement.target)} su ${p.achievement.target}.',
      textAlign: TextAlign.center,
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
    ],
  ),
);

/// Festa per i traguardi appena sbloccati (sopra un velo scuro, uguale nei due temi).
Future<void> showUnlockCelebration(
  BuildContext context,
  List<Achievement> unlocked,
) {
  Haptics.heavy();
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Chiudi',
    barrierColor: MilanacColors.black.withValues(alpha: .9),
    transitionDuration: const Duration(milliseconds: 450),
    pageBuilder: (context, _, _) => Center(
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                unlocked.length == 1
                    ? 'TRAGUARDO SBLOCCATO!'
                    : '${unlocked.length} TRAGUARDI SBLOCCATI!',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: sportFont,
                  color: MilanacColors.goldLight,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 18,
                runSpacing: 18,
                children: [
                  for (final a in unlocked)
                    SizedBox(
                      width: 110,
                      child: Column(
                        children: [
                          BadgeIcon(achievement: a, size: 84),
                          const SizedBox(height: 8),
                          Text(
                            a.title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: MilanacColors.ivory,
                            ),
                          ),
                          Text(
                            a.description,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: MilanacColors.ivoryMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              FilledButton(
                // Il velo è sempre scuro: l'oro pieno anche nel tema chiaro.
                style: FilledButton.styleFrom(
                  backgroundColor: MilanacColors.gold,
                  foregroundColor: MilanacColors.ink,
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Grande!'),
              ),
            ],
          ),
        ),
      ),
    ),
    transitionBuilder: (context, animation, _, child) => ScaleTransition(
      scale: CurvedAnimation(parent: animation, curve: Curves.elasticOut),
      child: FadeTransition(opacity: animation, child: child),
    ),
  );
}
