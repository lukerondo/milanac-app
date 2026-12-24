import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/theme.dart';
import '../../shared/column_sides.dart';
import '../../shared/scene.dart';
import '../../shared/ui.dart';
import '../carta/card_editor.dart';
import '../carta/live_card.dart';
import '../carta/mini_card.dart';
import '../carte/special_cards_repository.dart';
import '../foto/photo_upload.dart';
import '../presenze/attendance.dart';
import '../presenze/attendance_repository.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';

/// La testata della Home: lo stadio di notte, il saluto e la tua carta. Il prato finisce
/// sotto [child] (la card della serata), che ci sta appoggiata sopra.
class HomeHero extends ConsumerWidget {
  const HomeHero({super.key, required this.child});
  final Widget child;

  /// Quanto lo stadio continua sotto la card della serata.
  static const _overlap = 96.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final me = ref.watch(profileProvider).value;
    final member = ref
        .watch(rosaProvider)
        .value
        ?.where((m) => m.id == me?.id)
        .firstOrNull;
    // La data di oggi in Italia.
    final today = italianDay(ref.watch(clockProvider)());
    final date = DateFormat('EEEE d MMMM', 'it').format(today);
    final name = (me?.firstName?.trim().isNotEmpty ?? false)
        ? me!.firstName!.trim()
        : (me?.displayName.trim().split(' ').first ?? '');
    final streak = me == null
        ? 0
        : attendanceStreak(
            me.id,
            ref.watch(attendanceProvider).value ?? const [],
            today,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -ColumnSides.of(context),
              right: -ColumnSides.of(context),
              top: 0,
              bottom: -_overlap,
              child: StadiumBackdrop(
                fadeInto: p.bg,
                fadeFrom: .7,
                alignment: const Alignment(0, .5),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 12, 26),
              child: Row(
                children: [
                  Expanded(
                    child: _Greeting(
                      date: '${date[0].toUpperCase()}${date.substring(1)}',
                      name: name,
                      pill: _pill(context, ref, member, streak),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _MyCard(member: member),
                ],
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          // Una voce a parte per il lettore di schermo: la domanda della serata resta
          // attaccata ai suoi pulsanti, non alla data della testata.
          child: Semantics(container: true, child: child),
        ),
      ],
    );
  }

  /// Sotto il nome, una cosa sola: l'invito a mettere la foto a chi ha la carta grigia, poi
  /// a scrivere le statistiche, altrimenti la serie di serate di fila.
  Widget? _pill(
    BuildContext context,
    WidgetRef ref,
    Member? member,
    int streak,
  ) {
    if (member != null && member.avatarPath == null) {
      return HeroPill(
        icon: Icons.photo_camera_rounded,
        label: 'Carica la foto',
        solid: true,
        onTap: () => changeMemberPhoto(context, ref, memberId: member.id),
      );
    }
    if (member != null && !member.futStats.hasAnyFor(member.fieldPosition)) {
      return HeroPill(
        icon: Icons.style_rounded,
        label: 'Completa la carta',
        solid: true,
        onTap: () => showCardEditor(context, member),
      );
    }
    if (streak >= 2) {
      return HeroPill(
        icon: Icons.local_fire_department_rounded,
        label: '$streak serate di fila',
        onTap: () => context.go('/presenze?scheda=statistiche'),
      );
    }
    return null;
  }
}

/// Data, saluto e nome, con sotto la pillola.
class _Greeting extends StatelessWidget {
  const _Greeting({required this.date, required this.name, this.pill});
  final String date;
  final String name;
  final Widget? pill;

  static const _shadow = [Shadow(blurRadius: 14, color: Color(0xCC000000))];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Semantics(
        container: true,
        child: Text(
          date,
          style: const TextStyle(
            color: HeroText.secondary,
            fontSize: 15,
            fontWeight: FontWeight.w500,
            shadows: _shadow,
          ),
        ),
      ),
      const SizedBox(height: 4),
      MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name.isEmpty ? 'CIAO' : 'CIAO,',
              style: const TextStyle(
                fontFamily: sportFont,
                fontWeight: FontWeight.w500,
                fontSize: 22,
                height: 1.15,
                letterSpacing: 1.6,
                color: HeroText.accent,
                shadows: _shadow,
              ),
            ),
            if (name.isNotEmpty)
              // Un nome lungo si stringe invece di andare a capo.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  name.toUpperCase(),
                  maxLines: 1,
                  style: const TextStyle(
                    fontFamily: sportFont,
                    fontWeight: FontWeight.w700,
                    fontSize: 44,
                    height: 1.15,
                    letterSpacing: .5,
                    color: HeroText.primary,
                    shadows: _shadow,
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      const SizedBox(width: 56, child: GoldRule()),
      if (pill != null) ...[const SizedBox(height: 14), pill!],
    ],
  );
}

/// Pillola sopra una testata scura: oro pieno ([solid]) per un invito, bordo d'oro per
/// un'informazione.
class HeroPill extends StatelessWidget {
  const HeroPill({
    super.key,
    required this.icon,
    required this.label,
    this.solid = false,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final bool solid;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = solid ? MilanacColors.ink : HeroText.accent;
    return Semantics(
      button: onTap != null,
      child: Material(
        color: solid
            ? MilanacColors.gold
            : MilanacColors.black.withValues(alpha: .6),
        shape: StadiumBorder(
          side: solid
              ? BorderSide.none
              : BorderSide(color: MilanacColors.gold.withValues(alpha: .7)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 14, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 19, color: color),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La tua carta accanto al saluto: entra una volta sola, resta un po' inclinata e ogni
/// tanto un riflesso le passa sopra. Un tocco e vola fino al profilo.
class _MyCard extends ConsumerWidget {
  const _MyCard({required this.member});

  /// null = la rosa non è ancora arrivata (il posto resta vuoto).
  final Member? member;

  static const _angle = .07;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = member;
    // Su un telefono stretto la carta lascia più posto al nome.
    final cardWidth = MediaQuery.sizeOf(context).width < 350 ? 104.0 : 118.0;
    final height = cardWidth * MiniCard.height / MiniCard.width;
    if (m == null) return SizedBox(width: cardWidth + 12, height: height);
    final special = ref.watch(activeSpecialCardProvider(m.id));
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return SizedBox(
      width: cardWidth + 12,
      height: height,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: still ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutBack,
        builder: (context, t, child) => Opacity(
          opacity: t.clamp(0, 1),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..translateByDouble(0, 36 * (1 - t), 0, 1)
              ..rotateZ(_angle + .25 * (1 - t))
              ..scaleByDouble(.84 + .16 * t, .84 + .16 * t, 1, 1),
            child: child,
          ),
        ),
        child: Center(
          child: SizedBox(
            width: cardWidth,
            child: DecoratedBox(
              // L'alone dietro la carta, del suo colore.
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: (special?.kind.color ?? MilanacColors.gold)
                        .withValues(alpha: .38),
                    blurRadius: 34,
                    spreadRadius: -14,
                  ),
                ],
              ),
              child: LiveCard(
                special: special?.kind,
                child: MiniCard(
                  member: m,
                  onTap: () => context.push('/profilo'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
