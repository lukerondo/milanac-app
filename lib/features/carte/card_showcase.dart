import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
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

  static const _wood = Color(0xFF1B1711);
  static const _back = Color(0xFF0F0E0D);
  static const _gap = 8.0, _side = 12.0;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.vertical(
      top: Radius.circular(first ? 18 : 0),
      bottom: Radius.circular(last ? 18 : 0),
    );
    return RepaintBoundary(
      child: Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: AppPalette.dark.heroBorder),
        ),
        decoration: BoxDecoration(borderRadius: radius, color: _back),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, box) {
            // Quattro per ripiano (una per reparto), cinque se c'è anche la blu.
            final perRow = cards.length == 5 ? 5 : 4;
            final width = math.min(
              96.0,
              (box.maxWidth - 2 * _side - (perRow - 1) * _gap) / perRow,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < cards.length; i += perRow)
                  _row(
                    i == 0,
                    cards.sublist(i, math.min(i + perRow, cards.length)),
                    width,
                    MediaQuery.textScalerOf(context).scale(13) * 1.3,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _row(
    bool withTitle,
    List<SpecialCard> row,
    double width,
    double nameHeight,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DecoratedBox(
        // La luce del mobile: scende dal centro del ripiano.
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -1.1),
            radius: 1.5,
            colors: [Color(0x66E8C96A), Color(0x1FE8C96A), Color(0x00E8C96A)],
            stops: [0, .45, 1],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(_side, 12, _side, 6),
          child: Column(
            children: [
              if (withTitle) ...[
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: HeroText.primary,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              _spread([
                for (final c in row)
                  SizedBox(
                    width: width,
                    child: MiniCard(
                      member: cardOwner(members, c),
                      card: c,
                      flies: false,
                      onTap: () => onOpen(c),
                    ),
                  ),
              ]),
            ],
          ),
        ),
      ),
      DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFF8F6E1C), width: 1.2)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2C2415), _wood],
          ),
          boxShadow: [
            BoxShadow(
              color: Color(0x99000000),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(_side, 5, _side, 7),
          child: ExcludeSemantics(
            child: _spread([
              for (final c in row)
                SizedBox(
                  width: width,
                  child: Column(
                    children: [
                      // Un nome lungo si stringe, ma la riga sotto resta allineata.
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
                      Text(
                        '${c.reparto} +${c.bonus}',
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: sportFont,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          height: 1.2,
                          color: c.isBlue
                              ? CardColors.blueText
                              : HeroText.accent,
                        ),
                      ),
                    ],
                  ),
                ),
            ]),
          ),
        ),
      ),
    ],
  );

  static Widget _spread(List<Widget> children) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, c) in children.indexed) ...[
        if (i > 0) const SizedBox(width: _gap),
        c,
      ],
    ],
  );
}
