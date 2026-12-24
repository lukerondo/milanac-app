import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Il filo d'oro in cima alle schermate: la firma del tema nero oro.
class GoldRule extends StatelessWidget {
  const GoldRule({super.key, this.height = 3});
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            MilanacColors.goldDeep,
            MilanacColors.goldLight,
            MilanacColors.goldDeep,
          ],
        ),
      ),
    ),
  );
}

/// Etichetta di una sezione (maiuscolo, spaziata, grigia o oro).
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.gold = false, this.trailing});
  final String text;
  final bool gold;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.3,
        color: gold ? context.pal.accentText : context.pal.textMuted,
      ),
    );
    if (trailing == null) return label;
    // Su un telefono stretto o con il testo grande quello che sta a destra va sotto,
    // invece di schiacciare il titolo.
    return OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      spacing: 8,
      overflowSpacing: 4,
      children: [label, trailing!],
    );
  }
}

/// Medaglie e trofei uno accanto all'altro: tre per riga sui telefoni, fino a sei dove c'è
/// posto, due quando con il testo grande i nomi si spezzerebbero.
class MedalGrid extends StatelessWidget {
  const MedalGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Lo spazio che serve alla parola più lunga ("settimana") in grassetto.
      final word = MediaQuery.textScalerOf(context).scale(74);
      final perRow = math.max(
        2,
        math.min(
          (box.maxWidth / 110).floor().clamp(3, 6),
          (box.maxWidth / word).floor(),
        ),
      );
      return Wrap(
        children: [
          for (final c in children)
            SizedBox(width: (box.maxWidth / perRow).floorToDouble(), child: c),
        ],
      );
    },
  );
}

/// Card del tema: superficie con bordo sottile; [important] = bordo oro
/// (solo per ciò che conta oggi), [hero] = card in evidenza a fondo scuro caldo.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.important = false,
    this.hero = false,
    this.onTap,
    this.radius = 18,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool important;
  final bool hero;
  final VoidCallback? onTap;
  final double radius;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(
        color:
            borderColor ??
            (hero
                ? p.heroBorder
                : important
                ? p.importantBorder
                : p.border),
      ),
    );
    final content = Padding(padding: padding, child: child);
    final card = Material(
      color: color ?? (hero ? p.hero : p.surface),
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: p.isDark ? const _TopLight() : null,
        child: onTap == null ? content : InkWell(onTap: onTap, child: content),
      ),
    );
    if (p.isDark) return card;
    return DecoratedBox(
      decoration: ShapeDecoration(shape: shape, shadows: _shadows),
      child: card,
    );
  }

  /// Nel tema chiaro le schede si staccano dal fondo con un'ombra leggera.
  static const _shadows = [
    BoxShadow(color: Color(0x14000000), blurRadius: 18, offset: Offset(0, 6)),
    BoxShadow(color: Color(0x0F000000), blurRadius: 2, offset: Offset(0, 1)),
  ];
}

/// Nel tema scuro la luce arriva dall'alto: un velo chiaro sul bordo superiore della scheda,
/// appena percepibile.
class _TopLight extends CustomPainter {
  const _TopLight();

  static const _height = 64.0;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Rect.fromLTWH(0, 0, size.width, _height);
    canvas.drawRect(
      area,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x0CFFFFFF), Color(0x00FFFFFF)],
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_TopLight old) => false;
}

/// Testo sopra una card "hero": sempre avorio, con l'oro per i numeri.
class HeroText {
  static const primary = MilanacColors.ivory;
  static const secondary = MilanacColors.ivoryMuted;
  static const accent = MilanacColors.goldLight;
}

/// Il pulsante pieno sopra una scena scura: oro anche nel tema chiaro, dove quello di
/// serie è nero e non si vedrebbe.
final heroButtonStyle = FilledButton.styleFrom(
  backgroundColor: AppPalette.dark.accent,
  foregroundColor: AppPalette.dark.onAccent,
);

/// Selettore a schede in stile nero oro (scheda attiva con la pillola dorata).
class SegmentedTabs extends StatelessWidget {
  const SegmentedTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.icons,
  });

  final List<String> labels;
  final List<IconData>? icons;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.surfaceHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: _Segment(
                label: labels[i],
                icon: icons?[i],
                selected: i == selected,
                onTap: () => onSelected(i),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = selected ? p.accentText : p.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? p.accentTint : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(
            color: selected ? p.accentTintBorder : Colors.transparent,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 6),
                ],
                // Intera anche con il testo grande: si stringe invece di tagliarsi.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        color: color,
                        fontSize: 15,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Filtro a pillola (squadra, ruolo, categoria): selezionato con l'oro tenue.
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.square = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool square;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final radius = BorderRadius.circular(square ? 10 : 999);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? p.accentTint : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: selected ? p.chipBorder : p.borderStrong),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            // Larga quanto il testo anche dentro una Wrap.
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? p.accentText : p.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pallino con un numero (messaggi non letti, cose da fare).
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
    padding: const EdgeInsets.symmetric(horizontal: 6),
    decoration: const ShapeDecoration(
      color: MilanacColors.gold,
      shape: StadiumBorder(),
    ),
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          color: MilanacColors.ink,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

/// Riquadro con icona per un'azione o una sezione (fondo oro tenue, icona oro).
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.size = 40, this.solid = false});
  final IconData icon;
  final double size;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: solid ? MilanacColors.gold : p.accentTint,
        borderRadius: BorderRadius.circular(size * .3),
      ),
      child: Icon(
        icon,
        size: size * .55,
        color: solid ? MilanacColors.ink : p.accentText,
      ),
    );
  }
}

/// Chiama [onVisible] quando [child] torna a vedersi dopo essere stato nascosto: le
/// schede della barra in basso restano vive in memoria mentre se ne guarda un'altra, e
/// i dati che non arrivano in tempo reale si rileggono al ritorno (come la Formazione).
class OnVisible extends StatefulWidget {
  const OnVisible({super.key, required this.onVisible, required this.child});
  final VoidCallback onVisible;
  final Widget child;

  @override
  State<OnVisible> createState() => _OnVisibleState();
}

class _OnVisibleState extends State<OnVisible> {
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onVisible();
      });
    }
    _visible = visible;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
