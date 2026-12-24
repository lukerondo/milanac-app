import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart' show ContentWidth;
import '../../shared/member_photo.dart';
import '../../shared/silhouette.dart';
import '../carte/special_cards_repository.dart';
import '../rosa/member.dart';
import 'card_colors.dart';
import 'card_stats.dart';
import 'fut_card.dart' show CardPhoto;
import 'fut_card_skin.dart';

/// Colori (sopra, sotto, scritte) di una mini carta disegnata nel PDF della
/// formazione: carta speciale o livello dell'overall.
(Color, Color, Color) miniCardColors(int? overall, SpecialCard? special) =>
    switch (special?.kind) {
      CardSpecial.neroOro => CardColors.pdfNeroOro,
      CardSpecial.blu => CardColors.pdfBlu,
      null => switch (tierOf(overall)) {
        CardTier.vuota => CardColors.pdfVuota,
        CardTier.bronzo => CardColors.pdfBronzo,
        CardTier.argento => CardColors.pdfArgento,
        CardTier.oro => CardColors.pdfOro,
        CardTier.rossonera => CardColors.pdfRossonera,
      },
    };

/// Squadre scritte sotto il nome delle mini carte ("MILANAC", "FUTURO").
String _teamsShort(Set<Team> teams) => [
  for (final t in Team.values)
    if (teams.contains(t)) t.short,
].join(' · ');

/// Etichetta del volo della carta dalla Rosa (mini carta) alla carta grande.
Object cardHeroTag(String memberId) => 'carta-$memberId';

/// Mini carta del giocatore (Rosa): la stessa carta in piccolo, come nella rosa di FC.
/// Overall con il bonus, ruolo, foto (o omino), nome e squadre o tipo di carta
/// speciale. Disegnata a 140×200 e scalata alla cella; colori fissi.
class MiniCard extends ConsumerWidget {
  const MiniCard({
    super.key,
    required this.member,
    this.onTap,
    this.flies = true,
    this.card,
    this.shownWidth = width,
  });
  final Member member;
  final VoidCallback? onTap;

  /// Vola fino alla carta grande quando si apre. Falso dove la carta è solo un disegno
  /// (le tessere del Club): due voli con la stessa etichetta in una pagina non si può.
  final bool flies;

  /// La carta speciale da disegnare al posto di quella valida adesso: nella stessa
  /// settimana se ne possono avere due (blu e nero/oro), e in bacheca ci sono le vecchie.
  final SpecialCard? card;

  /// Quanto è larga sullo schermo quando è più grande che nella Rosa (sul palco): la
  /// cornice si decodifica a quella misura, altrimenti si vede sgranata.
  final double shownWidth;

  static const width = 140.0, height = 200.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final special = card ?? ref.watch(activeSpecialCardProvider(member.id));
    final overall = overallWith(member.overall, special);
    final kind = special?.kind;
    final skin = CardSkin.of(kind, member.overall);
    final label = switch (kind) {
      CardSpecial.neroOro => 'NERO/ORO',
      CardSpecial.blu => 'BLU ELETTRICO',
      null => _teamsShort(member.teams),
    };
    final description = [
      member.displayName,
      ?overall?.toString(),
      if (kind == CardSpecial.neroOro) 'carta nero e oro',
      if (kind == CardSpecial.blu) 'carta blu elettrico',
    ].join(', ');
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    final drawing = GestureDetector(
      onTap: onTap,
      // Oggetto disegnato a misura fissa e scalato: il testo grande del telefono non
      // deve spostare overall, ruolo e statistiche sulla foto.
      child: MediaQuery.withNoTextScaling(
        child: AspectRatio(
          aspectRatio: width / height,
          child: FittedBox(
            child: SizedBox(
              width: width,
              height: height,
              child: CardFrame(
                skin: skin,
                rimWidth: 1.8,
                decodeWidth: (shownWidth * dpr).ceil(),
                figure: CardPhoto(
                  member: member,
                  cacheWidth: (100 * dpr * 1.5 * shownWidth / width).ceil(),
                  shadow: false,
                ),
                child: DefaultTextStyle(
                  style: TextStyle(fontFamily: sportFont, color: skin.text),
                  child: Stack(
                    children: [
                      // Overall (con il bonus) e ruolo in alto a sinistra.
                      Positioned(
                        left: 10,
                        top: 20,
                        width: 40,
                        child: Column(
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                overall?.toString() ?? '–',
                                style: const TextStyle(
                                  fontSize: 31,
                                  fontWeight: FontWeight.w700,
                                  height: 1,
                                  letterSpacing: -.5,
                                ),
                              ),
                            ),
                            if (special != null)
                              Text(
                                '+${special.bonus}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  height: 1.1,
                                ),
                              ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                member.fieldPosition ?? '–',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 12,
                        right: 12,
                        top: 132,
                        height: 22,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              member.displayName.toUpperCase(),
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        top: 156,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: bodyFont,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: .7,
                              color: skin.label,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 173,
                        child: Center(
                          child: Image.asset(
                            'assets/images/stemma_256.png',
                            width: 15,
                            height: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      label: description,
      onTap: onTap,
      excludeSemantics: true,
      child: flies
          // Aprendola, la carta vola fino a quella grande. Non dalle schede nascoste: la
          // Rosa lasciata aperta in un'altra scheda non fa partire carte da fuori schermo.
          ? HeroMode(
              enabled: TickerMode.valuesOf(context).enabled,
              child: Hero(tag: cardHeroTag(member.id), child: drawing),
            )
          : drawing,
    );
  }
}

/// Ritratto tondo per le carte piccole (formazione in campo): la foto caricata dal
/// giocatore o l'omino del club.
class CardPortrait extends ConsumerWidget {
  const CardPortrait({
    super.key,
    required this.member,
    required this.size,
    this.special,
  });
  final Member member;
  final double size;
  final CardSpecial? special;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bg = switch (special) {
      CardSpecial.neroOro => CardColors.neroOroLine,
      CardSpecial.blu => CardColors.blueDeep,
      null => CardColors.portrait,
    };
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    final photo = memberPhoto(ref, member, cacheWidth: (size * dpr).ceil());
    final fallback = PlayerOmino(background: bg);
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: photo == null
            ? fallback
            : Image(
                image: photo,
                fit: BoxFit.cover,
                alignment: photoAlignment,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

/// Griglia di mini carte dentro una pagina che scorre, tre per riga; dove c'è più spazio
/// della colonna dei telefoni e dei tablet (schermi larghi) le carte per riga aumentano.
/// Si disegnano solo quelle in vista, anche con tutta la rosa.
class MiniCardGrid extends StatelessWidget {
  const MiniCardGrid({
    super.key,
    required this.members,
    required this.width,
    required this.onTap,
  });
  final List<Member> members;

  /// Larghezza della griglia.
  final double width;
  final void Function(Member) onTap;

  /// Carte per riga in una griglia larga [width].
  static int columnsFor(double width) =>
      width <= ContentWidth.maxWidth ? 3 : (width / 200).floor().clamp(3, 6);

  @override
  Widget build(BuildContext context) => SliverGrid.builder(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columnsFor(width),
      mainAxisSpacing: 12,
      crossAxisSpacing: 10,
      childAspectRatio: MiniCard.width / MiniCard.height,
    ),
    itemCount: members.length,
    itemBuilder: (_, i) =>
        MiniCard(member: members[i], onTap: () => onTap(members[i])),
  );
}
