import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/theme.dart';
import '../carta/carta_page.dart' show openPlayerCard;
import '../carta/mini_card.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'carte_speciali_page.dart' show openSpecialCards;
import 'special_cards_repository.dart';

/// Nella Home, nei due giorni dopo l'assegnazione: le carte della settimana da scorrere
/// di lato, la propria per prima. Dopo sono una notizia vecchia e restano nel Club.
class WeekStrip extends ConsumerWidget {
  const WeekStrip({super.key});

  static const _news = Duration(days: 2);
  static const _width = 105.0;
  static const _height = _width * MiniCard.height / MiniCard.width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final myId = ref.watch(profileProvider).value?.id;
    final members = {
      for (final m in ref.watch(rosaProvider).value ?? const <Member>[])
        m.id: m,
    };
    final cards = [
      for (final c
          in ref.watch(specialCardsProvider).value ?? const <SpecialCard>[])
        if (c.activeAt(now) && members.containsKey(c.playerId)) c,
    ]..sort(compareCardsForDisplay);
    if (!cards.any((c) => now.difference(c.startsAt) < _news)) {
      return const SizedBox.shrink();
    }
    final ordered = [
      ...cards.where((c) => c.playerId == myId),
      ...cards.where((c) => c.playerId != myId),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'CARTE DELLA SETTIMANA',
                    style: TextStyle(
                      fontFamily: sportFont,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: .4,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => openSpecialCards(context),
                  child: const Text('Tutte'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: _height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: ordered.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final card = ordered[i];
                final drawing = SizedBox(
                  width: _width,
                  child: MiniCard(
                    member: members[card.playerId]!,
                    card: card,
                    flies: false,
                    onTap: () => openPlayerCard(context, card.playerId),
                  ),
                );
                return card.playerId == myId ? _Mine(child: drawing) : drawing;
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// La propria carta, con l'etichetta che la fa trovare subito.
class _Mine extends StatelessWidget {
  const _Mine({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Stack(
      children: [
        child,
        Positioned(
          top: 8,
          right: 6,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: MilanacColors.goldLight,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                child: Text(
                  'TUA',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .6,
                    color: MilanacColors.ink,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
