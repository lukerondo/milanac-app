import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'ui.dart';

/// Il mobile della bacheca: ripiani uno sotto l'altro senza spazio ([first] e [last]
/// arrotondano gli angoli del primo e dell'ultimo). Scuro in tutti e due i temi.
class ShelfCase extends StatelessWidget {
  const ShelfCase({
    super.key,
    this.first = true,
    this.last = true,
    required this.child,
  });
  final bool first;
  final bool last;
  final Widget child;

  static const _back = Color(0xFF0F0E0D);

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
        // Le onde dei tocchi si disegnano sopra la luce del ripiano.
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

/// Un ripiano: gli oggetti in piedi sotto la luce e le targhette sul legno.
class Shelf extends StatelessWidget {
  const Shelf({
    super.key,
    this.title,
    required this.objects,
    this.labels = const [],
    this.gap = 8,
  });
  final String? title;
  final List<Widget> objects;

  /// Una per oggetto e larghe uguale; vuote = solo il legno.
  final List<Widget> labels;
  final double gap;

  static const side = 12.0;
  static const _wood = Color(0xFF1B1711);

  @override
  Widget build(BuildContext context) => Column(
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
          padding: const EdgeInsets.fromLTRB(side, 12, side, 6),
          child: Column(
            children: [
              if (title case final title?) ...[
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
              _spread(objects, CrossAxisAlignment.end),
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
          padding: const EdgeInsets.fromLTRB(side, 5, side, 7),
          child: _spread(labels, CrossAxisAlignment.start),
        ),
      ),
    ],
  );

  Widget _spread(List<Widget> children, CrossAxisAlignment align) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: align,
    children: [
      for (final (i, c) in children.indexed) ...[
        if (i > 0) SizedBox(width: gap),
        c,
      ],
    ],
  );
}
