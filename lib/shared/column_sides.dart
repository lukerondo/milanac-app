import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show BoxHitTestResult;

/// Quanto spazio resta a ogni lato della colonna al centro (`ContentWidth`) sui tablet e sui
/// PC; zero sui telefoni.
class ColumnSides extends InheritedWidget {
  const ColumnSides({super.key, required this.width, required super.child});
  final double width;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ColumnSides>()?.width ?? 0;

  /// Il ritaglio di un elenco con uno sfondo che continua sui lati: l'elenco non deve
  /// tagliarlo.
  static Clip clipOf(BuildContext context) =>
      of(context) > 0 ? Clip.none : Clip.hardEdge;

  @override
  bool updateShouldNotify(ColumnSides old) => old.width != width;
}

/// Una fascia colorata da un bordo all'altro dello schermo, con il contenuto nella colonna.
class WideBand extends StatelessWidget {
  const WideBand({super.key, required this.decoration, required this.child});
  final Decoration decoration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final side = ColumnSides.of(context);
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          left: -side,
          right: -side,
          child: DecoratedBox(decoration: decoration),
        ),
        child,
      ],
    );
  }
}

/// I lati della colonna non sono zone morte: il dito e la rotella del mouse scorrono
/// l'elenco che si vede a quell'altezza. I comandi stanno dietro alla colonna, quindi
/// dentro non cambia niente.
class SideScroll extends StatefulWidget {
  const SideScroll({super.key, required this.enabled, required this.child});

  /// Ci sono dei lati.
  final bool enabled;
  final Widget child;

  @override
  State<SideScroll> createState() => _SideScrollState();
}

class _SideScrollState extends State<SideScroll> {
  ScrollHoldController? _hold;
  Drag? _drag;

  /// L'elenco verticale che al centro della colonna si vede all'altezza di [global] (il più
  /// esterno); null se lì non c'è niente da scorrere.
  ScrollPosition? _listAt(Offset global) {
    final box = context.findRenderObject()! as RenderBox;
    final hits = BoxHitTestResult();
    box.hitTest(
      hits,
      position: Offset(box.size.width / 2, box.globalToLocal(global).dy),
    );
    final under = {for (final h in hits.path) h.target};
    ScrollPosition? found;
    void visit(Element element) {
      if (found != null) return;
      if (element case StatefulElement(state: final ScrollableState list)
          when under.contains(list.notificationContext?.findRenderObject())) {
        final p = list.position;
        if (p.axis == Axis.vertical && p.physics.shouldAcceptUserOffset(p)) {
          found = p;
          return;
        }
      }
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  // Un elenco che sta ancora correndo si ferma sotto il dito.
  void _down(DragDownDetails details) =>
      _hold = _listAt(details.globalPosition)?.hold(() => _hold = null);

  void _start(DragStartDetails details) {
    _drag = _listAt(details.globalPosition)?.drag(details, () => _drag = null);
    _hold?.cancel();
  }

  void _cancel() {
    _hold?.cancel();
    _drag?.cancel();
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final list = _listAt(event.position);
    if (list == null) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final dy = event.scrollDelta.dy;
      list.pointerScroll(
        axisDirectionIsReversed(list.axisDirection) ? -dy : dy,
      );
      event.respond(allowPlatformDefault: false);
    });
  }

  @override
  void deactivate() {
    // La pagina si chiude mentre si trascina: l'elenco se ne va con lei.
    _hold = null;
    _drag = null;
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: widget.enabled
            ? Listener(
                onPointerSignal: _wheel,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  // Come gli elenchi: con il mouse si usa la rotella.
                  supportedDevices: ScrollConfiguration.of(context).dragDevices,
                  onVerticalDragDown: _down,
                  onVerticalDragStart: _start,
                  onVerticalDragUpdate: (d) => _drag?.update(d),
                  onVerticalDragEnd: (d) => _drag?.end(d),
                  onVerticalDragCancel: _cancel,
                ),
              )
            : const SizedBox.shrink(),
      ),
      widget.child,
    ],
  );
}
