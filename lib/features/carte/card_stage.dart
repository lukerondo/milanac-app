import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/auth/profile.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/stage.dart';
import '../../shared/ui.dart';
import '../../shared/wide_layout.dart';
import '../carta/card_colors.dart';
import '../carta/carta_page.dart';
import '../carta/fut_card_skin.dart';
import '../carta/live_card.dart';
import '../carta/mini_card.dart';
import '../rosa/member.dart';
import 'special_cards_repository.dart';

/// Il giocatore di una carta anche se non è più in rosa: la carta resta, senza foto.
Member cardOwner(Map<String, Member> members, SpecialCard card) =>
    members[card.playerId] ??
    Member(
      id: card.playerId,
      displayName: 'Ex membro',
      role: ClubRole.giocatore,
      joinedAt: card.startsAt,
      active: false,
      teams: {card.team ?? Team.milanac},
    );

/// L'ordine sul palco: dall'attacco alla porta con le blu elettrico, le più rare, in
/// mezzo. Si apre da lì, con una carta per lato.
List<SpecialCard> stageOrder(Iterable<SpecialCard> cards) {
  final sorted = cards.toList()..sort(compareCardsForDisplay);
  final blue = sorted.where((c) => c.isBlue);
  final gold = sorted.where((c) => !c.isBlue).toList();
  final half = (gold.length + 1) ~/ 2;
  return [...gold.take(half), ...blue, ...gold.skip(half)];
}

/// Perché ha la carta: il motivo della blu, o il reparto per cui l'ha scelto il Direttivo.
String cardReason(SpecialCard card) => card.isBlue
    ? card.reason ?? 'Tripletta o tre partite di fila senza subire gol'
    : switch (card.reparto) {
        'POR' => 'Scelto dal Direttivo per la porta',
        'DIF' => 'Scelto dal Direttivo per la difesa',
        'CEN' => 'Scelto dal Direttivo per il centrocampo',
        _ => "Scelto dal Direttivo per l'attacco",
      };

/// Le carte speciali di una settimana sul palco: da scorrere di lato, una alla volta
/// sotto i riflettori. Un tocco apre la carta grande. Sta sopra uno [StageBackdrop].
class SpecialCardsStage extends StatefulWidget {
  const SpecialCardsStage({
    super.key,
    required this.cards,
    required this.members,
    required this.title,
    this.lines = const [],
    this.initial,
  });

  /// Le carte (almeno una), nell'ordine del palco ([stageOrder]).
  final List<SpecialCard> cards;
  final Map<String, Member> members;

  /// "QUESTA SETTIMANA · 2ª GIORNATA" e, sotto, partita e scadenza.
  final String title;
  final List<String> lines;

  /// Da quale carta si comincia (id); di solito la prima blu, o quella in mezzo.
  final String? initial;

  @override
  State<SpecialCardsStage> createState() => _SpecialCardsStageState();
}

class _SpecialCardsStageState extends State<SpecialCardsStage>
    with SingleTickerProviderStateMixin {
  /// Il riflesso che passa una volta sola sulla carta arrivata al centro.
  late final _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late int _index = _first;
  int? _shone;
  PageController? _pages;

  int get _first {
    final cards = widget.cards;
    final asked = cards.indexWhere((c) => c.id == widget.initial);
    if (asked >= 0) return asked;
    final blue = cards.indexWhere((c) => c.isBlue);
    return blue >= 0 ? blue : (cards.length - 1) ~/ 2;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _arrived());
  }

  @override
  void didUpdateWidget(SpecialCardsStage old) {
    super.didUpdateWidget(old);
    // Una carta è scaduta: l'indice resta dentro l'elenco.
    if (_index >= widget.cards.length) _index = widget.cards.length - 1;
  }

  @override
  void dispose() {
    _shine.dispose();
    _pages?.dispose();
    super.dispose();
  }

  void _arrived() {
    if (!mounted || _shone == _index) return;
    _shone = _index;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _shine.forward(from: 0);
  }

  void _goTo(int i) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages?.jumpToPage(i);
      return;
    }
    _pages?.animateToPage(
      i,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  /// Un tocco su una carta di lato la porta al centro, su quella al centro la apre (con
  /// il lettore di schermo si apre sempre: "al centro" non si vede).
  void _tap(int i) {
    if (i != _index && !MediaQuery.accessibleNavigationOf(context)) {
      _goTo(i);
    } else {
      openPlayerCard(context, widget.cards[i].playerId);
    }
  }

  /// La posizione dello scorrimento, anche a metà tra due carte.
  double get _page {
    final c = _pages;
    if (c == null || !c.hasClients || !c.position.haveDimensions) {
      return _index.toDouble();
    }
    return c.page ?? _index.toDouble();
  }

  /// La luce passa dal colore di una carta a quello dell'altra mentre si scorre.
  Color get _light {
    Color of(int i) => widget.cards[i.clamp(0, widget.cards.length - 1)].isBlue
        ? CardColors.blue
        : MilanacColors.gold;
    final page = _page;
    return Color.lerp(of(page.floor()), of(page.ceil()), page - page.floor())!;
  }

  /// Il passo tra una carta e l'altra dipende dalla larghezza: cambiandola (telefono
  /// girato, finestra del browser) serve un regolatore nuovo, fermo sulla stessa carta.
  PageController _controllerFor(double fraction) {
    final current = _pages;
    if (current != null && current.viewportFraction == fraction) return current;
    if (current != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => current.dispose());
    }
    return _pages = PageController(
      viewportFraction: fraction,
      initialPage: _index,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final cards = widget.cards;
      final cardWidth = switch (box.maxWidth) {
        < 360 => 158.0,
        < 700 => 184.0,
        _ => 210.0,
      };
      final card = Size(
        cardWidth,
        cardWidth * MiniCard.height / MiniCard.width,
      );
      // La carta accanto è al 76%: con questo passo sfiora quella al centro.
      final step = cardWidth * (1 + .76) / 2 + 6;
      final pages = _controllerFor((step / box.maxWidth).clamp(.1, 1.0));
      final many = cards.length > 1;
      return _StageColumn(
        title: widget.title,
        lines: widget.lines,
        scene: SizedBox(
          height: card.height + 24,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: pages,
                    builder: (_, _) => CustomPaint(
                      painter: StageLightPainter(color: _light, object: card),
                    ),
                  ),
                ),
              ),
              _cards(pages, card),
            ],
          ),
        ),
        children: [
          // Tutte insieme, se ne vede una: il palco è alto quanto la didascalia più
          // lunga e scorrendo non cambia misura.
          IndexedStack(
            index: _index,
            alignment: Alignment.topCenter,
            children: [
              for (final c in cards)
                StageCaption(
                  title: '${c.kind.label.toUpperCase()} · ${c.reparto}',
                  color: c.isBlue ? CardColors.blueText : HeroText.accent,
                  text: cardReason(c),
                ),
            ],
          ),
          if (many) ...[
            SizedBox(height: isWideLayout(context) ? 4 : 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Sul computer si passa da una carta all'altra anche con le frecce.
                if (isWideLayout(context))
                  _Arrow(
                    left: true,
                    onTap: _index == 0 ? null : () => _goTo(_index - 1),
                  ),
                _Dots(count: cards.length, index: _index),
                if (isWideLayout(context))
                  _Arrow(
                    left: false,
                    onTap: _index == cards.length - 1
                        ? null
                        : () => _goTo(_index + 1),
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );

  Widget _cards(
    PageController pages,
    Size card,
  ) => NotificationListener<ScrollEndNotification>(
    onNotification: (_) {
      _arrived();
      return false;
    },
    // Sul computer si trascina anche con il mouse.
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        dragDevices: PointerDeviceKind.values.toSet(),
        scrollbars: false,
      ),
      child: PageView.builder(
        // Con un passo nuovo si ricomincia da capo, fermi sulla stessa carta.
        key: ValueKey(pages.viewportFraction),
        controller: pages,
        clipBehavior: Clip.none,
        itemCount: widget.cards.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) => AnimatedBuilder(
          animation: pages,
          // Le carte si disegnano una volta sola: scorrendo cambiano posto, misura e luce.
          child: RepaintBoundary(
            child: _StageCard(
              card: widget.cards[i],
              member: cardOwner(widget.members, widget.cards[i]),
              width: card.width,
              shine: i == _index ? _shine : null,
              onTap: widget.members.containsKey(widget.cards[i].playerId)
                  ? () => _tap(i)
                  : null,
            ),
          ),
          builder: (_, child) {
            final away = (i - _page).clamp(-1.0, 1.0);
            final scale = 1 - .24 * away.abs();
            return Transform(
              alignment: const Alignment(0, .6),
              transform: Matrix4.identity()
                ..rotateZ(away * 4 * math.pi / 180)
                ..scaleByDouble(scale, scale, 1, 1),
              // Il passo è più stretto della carta: sporge un poco dal suo posto.
              child: OverflowBox(
                minWidth: card.width,
                maxWidth: card.width,
                minHeight: card.height,
                maxHeight: card.height,
                child: CustomPaint(
                  foregroundPainter: _ShadePainter(.5 * away.abs()),
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// Nessuna carta in corso: il palco con tre carte ancora senza nome.
class EmptyCardsStage extends StatelessWidget {
  const EmptyCardsStage({super.key, this.onAssign});

  /// Apre l'ultima partita, da dove il Direttivo assegna le carte.
  final VoidCallback? onAssign;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth < 360 ? 118.0 : 136.0;
      final card = Size(width, width * MiniCard.height / MiniCard.width);
      final step = width * (1 + .76) / 2 + 4;
      return _StageColumn(
        title: 'Questa settimana',
        scene: ExcludeSemantics(
          child: SizedBox(
            height: card.height + 24,
            width: double.infinity,
            child: CustomPaint(
              painter: StageLightPainter(
                color: MilanacColors.gold,
                object: card,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  for (final side in const [-1, 1, 0])
                    Transform(
                      alignment: const Alignment(0, .6),
                      transform: Matrix4.identity()
                        ..translateByDouble(side * step, 0, 0, 1)
                        ..rotateZ(side * 4 * math.pi / 180)
                        ..scaleByDouble(
                          side == 0 ? 1 : .76,
                          side == 0 ? 1 : .76,
                          1,
                          1,
                        ),
                      child: SizedBox.fromSize(
                        size: card,
                        child: BlankCard(dim: side == 0 ? .15 : .5),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        children: [
          const StageCaption(
            title: 'NESSUN PREMIATO, PER ORA',
            text: 'Si assegnano dopo la prossima partita.',
          ),
          if (onAssign != null) ...[
            const SizedBox(height: 16),
            FilledButton(
              style: heroButtonStyle,
              onPressed: onAssign,
              child: const Text("Assegna quelle dell'ultima partita"),
            ),
          ],
        ],
      );
    },
  );
}

/// Il palco dall'alto in basso: titolo, carte sotto le luci ([scene]) e didascalia.
class _StageColumn extends StatelessWidget {
  const _StageColumn({
    required this.title,
    this.lines = const [],
    required this.scene,
    required this.children,
  });
  final String title;
  final List<String> lines;
  final Widget scene;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      // Si disegna dal basso in alto: i fasci di luce passano dietro al titolo.
      Column(
        verticalDirection: VerticalDirection.up,
        children: [
          scene,
          const SizedBox(height: 18),
          StageTitle(title, lines: lines),
        ],
      ),
      // Sotto la carta c'è la pedana illuminata: la didascalia comincia dopo.
      const SizedBox(height: 28),
      ...children,
    ],
  );
}

/// L'ombra su una carta fuori dal fascio di luce: scura, non trasparente. È la forma
/// della carta in nero sopra il disegno, molto meno cara di un filtro sul disegno.
class _ShadePainter extends CustomPainter {
  const _ShadePainter(this.dim);
  final double dim;

  @override
  void paint(Canvas canvas, Size size) {
    if (dim <= 0) return;
    // Un punto più grande, per coprire anche il bordo.
    canvas.drawPath(
      futCardPathIn((Offset.zero & size).inflate(1)),
      Paint()..color = MilanacColors.black.withValues(alpha: dim),
    );
  }

  @override
  bool shouldRepaint(_ShadePainter old) => old.dim != dim;
}

/// Una carta senza nome: la cornice grigia con il punto di domanda, in ombra ([dim]).
class BlankCard extends StatelessWidget {
  const BlankCard({super.key, this.dim = .3});
  final double dim;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => CustomPaint(
      foregroundPainter: _ShadePainter(dim),
      child: CardFrame(
        skin: CardSkin.vuota,
        rimWidth: 1.6,
        decodeWidth:
            (box.maxWidth * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 2))
                .ceil(),
        child: Align(
          alignment: const Alignment(0, -.35),
          child: Text(
            '?',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: sportFont,
              fontSize: box.maxWidth * .46,
              fontWeight: FontWeight.w600,
              height: 1.1,
              color: CardSkin.vuota.text.withValues(alpha: .5),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Il titolo in cima al palco: la settimana (o la giornata) e, sotto, che cosa è stato.
class StageTitle extends StatelessWidget {
  const StageTitle(this.title, {super.key, this.lines = const []});
  final String title;
  final List<String> lines;

  /// Su un telefono stretto la riga si stringe un poco invece di mandare a capo una
  /// parola sola; con il testo grande va a capo.
  static Widget _oneLine(BuildContext context, Widget text) =>
      MediaQuery.textScalerOf(context).scale(15) > 16
      ? text
      : FittedBox(fit: BoxFit.scaleDown, child: text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      children: [
        Text(
          title.toUpperCase(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
            color: HeroText.accent,
          ),
        ),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: _oneLine(
              context,
              Text(
                l,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: HeroText.secondary),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Sotto la carta al centro: che carta è e perché.
class StageCaption extends StatelessWidget {
  const StageCaption({
    super.key,
    required this.title,
    required this.text,
    this.color = HeroText.primary,
  });
  final String title;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Semantics(
      // Scorrendo, il lettore di schermo dice quale carta è arrivata al centro.
      liveRegion: true,
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: sportFont,
              fontSize: 20,
              fontWeight: FontWeight.w600,
              letterSpacing: .4,
              height: 1.25,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: HeroText.secondary),
          ),
        ],
      ),
    ),
  );
}

/// Una carta del palco, con il riflesso ([shine]) quando è al centro.
class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.card,
    required this.member,
    required this.width,
    required this.shine,
    required this.onTap,
  });
  final SpecialCard card;
  final Member member;
  final double width;
  final Animation<double>? shine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      MiniCard(
        member: member,
        card: card,
        shownWidth: width,
        flies: false,
        onTap: onTap,
      ),
      if (shine case final shine?)
        Positioned.fill(
          child: IgnorePointer(
            child: ClipPath(
              clipper: const FutCardClipper(),
              child: AnimatedBuilder(
                animation: shine,
                builder: (_, _) => CustomPaint(
                  painter: CardShinePainter(
                    sweep: shine.isAnimating ? shine.value : null,
                    tilt: Offset.zero,
                    special: card.kind,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// A che punto si è: la carta al centro è la pillola d'oro.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});
  final int count;
  final int index;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Carta ${index + 1} di $count',
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: const EdgeInsets.symmetric(horizontal: 3.5),
            width: i == index ? 22 : 7,
            height: 7,
            decoration: BoxDecoration(
              color: i == index
                  ? MilanacColors.goldLight
                  : MilanacColors.ivory.withValues(alpha: .34),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    ),
  );
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.left, required this.onTap});
  final bool left;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: left ? 'Carta precedente' : 'Carta successiva',
    onPressed: onTap,
    color: HeroText.accent,
    disabledColor: HeroText.secondary.withValues(alpha: .3),
    iconSize: 30,
    constraints: const BoxConstraints.tightFor(width: 48, height: 48),
    icon: Icon(left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded),
  );
}
