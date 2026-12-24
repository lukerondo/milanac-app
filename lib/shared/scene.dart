import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Le scene del club: immagini originali in assets/scene/, disegnate da
/// tools/scene/genera.sh. Scure in tutti e due i temi, come le carte: il testo che ci sta
/// sopra è sempre avorio e oro ([HeroText]).
abstract final class Scene {
  /// Lo stadio di notte visto dal campo.
  static const stadio = 'assets/scene/stadio.webp';

  static const tattiche = 'assets/scene/tattiche.webp';
  static const tornei = 'assets/scene/tornei.webp';
  static const mondo = 'assets/scene/mondo.webp';
  static const alboDoro = 'assets/scene/albo_doro.webp';
  static const regolamento = 'assets/scene/regolamento.webp';
  static const musica = 'assets/scene/musica.webp';

  /// Il colore di fondo delle scene (e della tessera finché l'immagine non c'è).
  static const fondo = Color(0xFF14110D);
}

/// Lo stadio di notte dietro una testata: più scuro a sinistra, dove sta il testo, e in
/// basso sfuma nel colore della pagina ([fadeInto]).
class StadiumBackdrop extends StatelessWidget {
  const StadiumBackdrop({
    super.key,
    this.fadeInto,
    this.fadeFrom = .62,
    this.alignment = Alignment.center,
  });

  /// Prepara lo stadio prima che si apra la Home (durante l'intro).
  static Future<void> precache(BuildContext context) =>
      precacheImage(const AssetImage(Scene.stadio), context);

  /// Colore in cui si perde il prato; null = il bordo resta netto.
  final Color? fadeInto;

  /// Da dove comincia a sfumare (frazione dell'altezza).
  final double fadeFrom;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Stack(
      fit: StackFit.expand,
      children: [
        // Quando sfuma, l'immagine finisce un punto prima della sfumatura: sul bordo di
        // un'altezza non intera resterebbe una riga scura, ben visibile sul tema chiaro.
        Padding(
          padding: EdgeInsets.only(bottom: fadeInto == null ? 0 : 1),
          child: DecoratedBox(
            decoration: const BoxDecoration(color: Scene.fondo),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    MilanacColors.black.withValues(alpha: .7),
                    MilanacColors.black.withValues(alpha: .34),
                    MilanacColors.black.withValues(alpha: 0),
                  ],
                  stops: const [0, .42, .8],
                ),
              ),
              child: Image.asset(
                Scene.stadio,
                fit: BoxFit.cover,
                alignment: alignment,
                width: double.infinity,
                height: double.infinity,
                // Di solito è già pronto (vedi [precache]); se arriva dopo, compare piano.
                frameBuilder: (_, child, frame, ready) => ready
                    ? child
                    : AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: const Duration(milliseconds: 300),
                        child: child,
                      ),
              ),
            ),
          ),
        ),
        if (fadeInto case final color?)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: 0),
                  color.withValues(alpha: .55),
                  color,
                ],
                stops: [fadeFrom, fadeFrom + (1 - fadeFrom) * .55, 1],
              ),
            ),
          ),
      ],
    ),
  );
}
