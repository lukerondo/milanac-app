import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'scene.dart';
import 'ui.dart';

/// Un foglio che si apre da solo: una scena del club con il titolo sopra, quello che c'è da
/// dire (scorre) e i pulsanti sempre in vista. [builder] costruisce uno [SceneSheet].
Future<T?> showSceneSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  clipBehavior: Clip.antiAlias,
  builder: builder,
);

class SceneSheet extends StatelessWidget {
  const SceneSheet({
    super.key,
    required this.scene,
    required this.title,
    required this.children,
    required this.actions,
  });

  /// Una di [Scene].
  final String scene;
  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Scene.fondo,
                    image: DecorationImage(
                      image: AssetImage(scene),
                      fit: BoxFit.cover,
                      // Il titolo sta in basso: lì l'immagine si scurisce.
                      colorFilter: ColorFilter.mode(
                        MilanacColors.black.withValues(alpha: .25),
                        BlendMode.darken,
                      ),
                    ),
                  ),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 150),
                    alignment: Alignment.bottomLeft,
                    padding: const EdgeInsets.fromLTRB(20, 60, 20, 14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          MilanacColors.black.withValues(alpha: 0),
                          MilanacColors.black.withValues(alpha: .85),
                        ],
                        stops: const [.25, 1],
                      ),
                    ),
                    child: Semantics(
                      header: true,
                      child: Text(
                        title.toUpperCase(),
                        style: const TextStyle(
                          fontFamily: sportFont,
                          fontWeight: FontWeight.w600,
                          fontSize: 26,
                          height: 1.2,
                          letterSpacing: .5,
                          color: HeroText.primary,
                        ),
                      ),
                    ),
                  ),
                ),
                const GoldRule(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, a) in actions.indexed) ...[
                if (i > 0) const SizedBox(height: 6),
                a,
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
