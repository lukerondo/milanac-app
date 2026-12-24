import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../shared/shelf.dart';
import '../../shared/ui.dart';
import '../carta/card_colors.dart';
import '../carta/mini_card.dart';
import '../risultati/result_ui.dart' show shortName;
import '../rosa/member.dart';
import 'card_stage.dart';
import 'special_cards_repository.dart';

/// Un ripiano della bacheca: le carte di una giornata passata in piedi sotto la luce, con
/// il nome sulla targhetta. I ripiani stanno uno sotto l'altro senza spazio, come un
/// mobile solo ([first] e [last] ne arrotondano gli angoli). Scuro in tutti e due i temi.
class ShowcaseShelf extends StatelessWidget {
  const ShowcaseShelf({
    super.key,
    required this.title,
    required this.cards,
    required this.members,
    required this.onOpen,
    this.first = true,
    this.last = true,
  });
  final String title;
  final List<SpecialCard> cards;
  final Map<String, Member> members;

  /// Rimette sul palco le carte di quella giornata, a partire da quella toccata.
  final void Function(SpecialCard card) onOpen;
  final bool first;
  final bool last;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) => ShelfCase(
    first: first,
    last: last,
    child: LayoutBuilder(
      builder: (context, box) {
        // Quattro per ripiano (una per reparto), cinque se c'è anche la blu.
        final perRow = cards.length == 5 ? 5 : 4;
        final width = math.min(
          96.0,
          (box.maxWidth - 2 * Shelf.side - (perRow - 1) * _gap) / perRow,
        );
        // Un nome lungo si stringe, ma la riga sotto resta allineata.
        final nameHeight = MediaQuery.textScalerOf(context).scale(13) * 1.3;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i += perRow)
              Shelf(
                title: i == 0 ? title : null,
                gap: _gap,
                objects: [
                  for (final c in cards.skip(i).take(perRow))
                    SizedBox(
                      width: width,
                      child: MiniCard(
                        member: cardOwner(members, c),
                        card: c,
                        flies: false,
                        onTap: () => onOpen(c),
                      ),
                    ),
                ],
                labels: [
                  for (final c in cards.skip(i).take(perRow))
                    ExcludeSemantics(
                      child: SizedBox(
                        width: width,
                        child: _label(c, nameHeight),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    ),
  );

  Widget _label(SpecialCard c, double nameHeight) => Column(
    children: [
      SizedBox(
        height: nameHeight,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            switch (members[c.playerId]) {
              final m? => shortName(m.displayName),
              null => 'Ex membro',
            },
            maxLines: 1,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: HeroText.primary,
            ),
          ),
        ),
      ),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${c.reparto} +${c.bonus}',
          style: TextStyle(
            fontFamily: sportFont,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            height: 1.2,
            color: c.isBlue ? CardColors.blueText : HeroText.accent,
          ),
        ),
      ),
    ],
  );
}
