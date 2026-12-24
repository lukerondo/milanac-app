import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/profile.dart';
import '../../core/theme.dart';
import '../../shared/scene.dart';
import '../../shared/ui.dart';
import '../carta/fut_card_skin.dart';
import '../carta/mini_card.dart';
import '../carte/special_cards_repository.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';

/// Una tessera del Club: la scena a tutto riquadro e, in basso, titolo e descrizione.
/// Scura in tutti e due i temi, come una locandina.
class ClubTile extends StatelessWidget {
  const ClubTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.scene,
    this.art,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Un'immagine di [Scene], oppure [art] disegnata dal vivo (carte dei giocatori).
  final String? scene;
  final Widget? art;

  /// Il testo del telefono, fino a dove titolo e descrizione stanno interi in una tessera
  /// (metà di 320 px).
  static TextScaler textScalerOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25);

  static Widget _fit(bool bigText, Widget text) => bigText
      ? text
      : FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: text,
        );

  @override
  Widget build(BuildContext context) {
    final scaler = textScalerOf(context);
    final bigText = scaler.scale(14) > 16;
    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Scene.fondo,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: AppPalette.dark.heroBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (scene != null)
              Image.asset(
                scene!,
                fit: BoxFit.cover,
                alignment: Alignment.topRight,
                gaplessPlayback: true,
              ),
            ?art,
            // Il fondo si scurisce dove sta il testo.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x000E0D0C),
                    Color(0xD90E0D0C),
                    Color(0xF70E0D0C),
                  ],
                  stops: [.36, .66, .86],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Un titolo lungo si stringe un poco invece di essere tagliato.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        title.toUpperCase(),
                        textScaler: scaler,
                        maxLines: 1,
                        style: const TextStyle(
                          fontFamily: sportFont,
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                          letterSpacing: .5,
                          color: HeroText.primary,
                        ),
                      ),
                    ),
                    // Su una riga sola; con il testo grande del telefono anche due.
                    _fit(
                      bigText,
                      Text(
                        subtitle,
                        textScaler: scaler,
                        maxLines: bigText ? 2 : 1,
                        overflow: bigText ? TextOverflow.ellipsis : null,
                        style: const TextStyle(
                          color: HeroText.secondary,
                          fontSize: 14,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Il tocco si vede anche sopra l'immagine.
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap),
            ),
          ],
        ),
      ),
    );
  }
}

/// Le carte aperte a ventaglio nell'angolo in alto a destra della tessera.
class _CardFan extends StatelessWidget {
  const _CardFan(this.members);
  final List<Member> members;

  /// Posto (dal centro del ventaglio) e inclinazione, da dietro a davanti.
  static const _places = {
    1: [(0.0, .06)],
    2: [(-.3, -.14), (.3, .12)],
    3: [(-.5, -.22), (.5, .22), (0.0, 0.0)],
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final height = box.maxHeight * .7;
      final width = height * MiniCard.width / MiniCard.height;
      final center = Offset(
        box.maxWidth - width * 1.12,
        box.maxHeight * .06 + height / 2,
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(.45, -.2),
            radius: .9,
            colors: [
              MilanacColors.gold.withValues(alpha: .26),
              MilanacColors.gold.withValues(alpha: 0),
            ],
          ),
        ),
        child: Stack(
          children: [
            for (final (i, (dx, angle)) in _places[members.length]!.indexed)
              Positioned(
                left: center.dx + dx * width - width / 2,
                top: center.dy - height / 2 + dx.abs() * height * .1,
                width: width,
                height: height,
                child: Transform.rotate(
                  angle: angle,
                  child: MiniCard(member: members[i], flies: false),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// La Rosa: le tre carte più forti del club (prima chi ha messo la foto).
class RosaFan extends ConsumerWidget {
  const RosaFan({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top =
        [
          for (final m in ref.watch(rosaProvider).value ?? const <Member>[])
            if (m.active && m.role != ClubRole.pending) m,
        ]..sort((a, b) {
          final photo =
              (b.avatarPath != null ? 1 : 0) - (a.avatarPath != null ? 1 : 0);
          return photo != 0
              ? photo
              : (b.overall ?? 0).compareTo(a.overall ?? 0);
        });
    if (top.isEmpty) return const SizedBox.shrink();
    // La più forte al centro, davanti alle altre.
    final cards = top.take(3).toList().reversed.toList();
    return _CardFan(cards);
  }
}

/// Le carte speciali: due premiati della settimana, se ci sono (la blu davanti).
class SpecialFan extends ConsumerWidget {
  const SpecialFan({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeSpecialCardsProvider);
    final gold = <Member>[], blue = <Member>[];
    for (final m in ref.watch(rosaProvider).value ?? const <Member>[]) {
      final card = active[m.id];
      if (m.active && card != null) (card.isBlue ? blue : gold).add(m);
    }
    final awarded = [...gold.take(blue.isEmpty ? 2 : 1), ...blue.take(1)];
    return awarded.isEmpty ? const _EmptySpecials() : _CardFan(awarded);
  }
}

/// Nessun premiato questa settimana: le due cornici vuote, in attesa di un nome.
class _EmptySpecials extends StatelessWidget {
  const _EmptySpecials();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final height = box.maxHeight * .74;
      final width = height * MiniCard.width / MiniCard.height;
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
      Widget card(CardSkin skin, double right, double angle) => Positioned(
        right: right,
        top: box.maxHeight * .06,
        width: width,
        height: height,
        child: Transform.rotate(
          angle: angle,
          child: CardFrame(
            skin: skin,
            rimWidth: 1.2,
            decodeWidth: (width * dpr).ceil(),
            child: Center(
              child: Image.asset(
                'assets/images/stemma_256.png',
                width: width * .5,
              ),
            ),
          ),
        ),
      );
      return Stack(
        children: [
          card(CardSkin.neroOro, width * .78, -.14),
          card(CardSkin.blu, width * .16, .12),
        ],
      );
    },
  );
}
