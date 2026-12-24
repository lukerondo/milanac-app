import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/italian_time.dart';
import '../../core/local_flags.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/faces.dart';
import '../rosa/member.dart';
import '../walkout/walkout_fx.dart';
import 'answer_stamp.dart';
import 'attendance.dart';

/// Quanti siamo per la serata, a colpo d'occhio: "SIAMO IN 7", le undici maglie che si riempiono,
/// i volti e i nomi di chi c'è. In Presenze e, più piccolo ([small]), nella scheda della Home.
class SquadCount extends ConsumerStatefulWidget {
  const SquadCount({
    super.key,
    required this.team,
    required this.day,
    required this.now,
    required this.members,
    required this.answers,
    required this.myId,
    this.small = false,
    this.faces = true,
  });
  final Team team;
  final DateTime day;
  final DateTime now;

  /// Chi gioca nella squadra, in ordine di nome.
  final List<Member> members;

  /// Le risposte del giorno, per giocatore.
  final Map<String, AttendanceEntry> answers;
  final String? myId;
  final bool small;

  /// I volti; la sera della partita li mostra già il Match Day.
  final bool faces;

  /// Gli undici in campo; una squadra più piccola è al completo quando ci sono tutti.
  int get needed => min(11, members.length);

  List<Member> _with(AttendanceStatus status) => [
    for (final m in members)
      if (m.id != myId && answers[m.id]?.status == status) m,
  ];

  AttendanceStatus? get _mine =>
      members.any((m) => m.id == myId) ? answers[myId]?.status : null;

  List<Jersey> get jerseys {
    final late = _with(AttendanceStatus.ritardo).length;
    final row = <Jersey>[
      for (final _ in _with(AttendanceStatus.presente))
        const Jersey(AttendanceStatus.presente),
      if (_mine == AttendanceStatus.presente)
        const Jersey(AttendanceStatus.presente, mine: true),
      for (var i = 0; i < late; i++) const Jersey(AttendanceStatus.ritardo),
      if (_mine == AttendanceStatus.ritardo)
        const Jersey(AttendanceStatus.ritardo, mine: true),
    ];
    // Quando siamo più di undici la mia resta tra quelle che si vedono.
    final mine = row.indexWhere((j) => j.mine);
    if (mine >= needed) row.insert(needed - 1, row.removeAt(mine));
    return [
      for (var i = 0; i < needed; i++)
        i < row.length ? row[i] : const Jersey(null),
    ];
  }

  @override
  ConsumerState<SquadCount> createState() => _SquadCountState();
}

class _SquadCountState extends ConsumerState<SquadCount>
    with SingleTickerProviderStateMixin {
  /// La festa per la squadra al completo: scintille e maglie che saltano, una volta per sera.
  late final _party = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  Timer? _partyTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _planParty();
  }

  @override
  void didUpdateWidget(covariant SquadCount oldWidget) {
    super.didUpdateWidget(oldWidget);
    _planParty();
  }

  @override
  void dispose() {
    _partyTimer?.cancel();
    _party.dispose();
    super.dispose();
  }

  /// Si festeggia solo stasera, con la scheda davanti agli occhi, e dopo il timbro della
  /// risposta: può essere stata proprio quella a completare la squadra.
  void _planParty() {
    final full =
        widget.needed > 1 &&
        !widget.jerseys.any((j) => j.status == null) &&
        widget.day == italianDay(widget.now) &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (!full) {
      _partyTimer?.cancel();
      _partyTimer = null;
      return;
    }
    _partyTimer ??= Timer(
      AnswerStamp.duration + const Duration(milliseconds: 100),
      _startParty,
    );
  }

  Future<void> _startParty() async {
    final flags = ref.read(localFlagsProvider);
    final key = 'al_completo_${widget.team.name}';
    final day = dateKey(widget.day);
    if (await flags.getString(key) == day) return;
    flags.setString(key, day).ignore();
    if (!mounted) return;
    Haptics.medium();
    _party.forward(from: 0).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final w = widget;
    final counts = DayCounts(w.members.map((m) => m.id), w.answers);
    final count = counts.present + counts.late;
    final past = w.day.isBefore(italianDay(w.now));
    final enough = count >= w.needed;
    final full = enough && w.needed > 1;
    final others = [
      ...w._with(AttendanceStatus.presente),
      ...w._with(AttendanceStatus.ritardo),
    ];
    final me = [
      for (final m in w.members)
        if (m.id == w.myId && (w.answers[m.id]?.isPresent ?? false)) m,
    ];
    final canStart =
        w.answers[w.myId] == null &&
        w.members.any((m) => m.id == w.myId) &&
        canAnswer(w.day, w.now);

    final title = switch (count) {
      0 => past ? 'Non c\'era nessuno' : 'Ancora nessuno',
      1 => past ? 'C\'era uno solo' : 'Per ora uno',
      _ => past ? 'Eravamo in ' : 'Siamo in ',
    };
    final missing = enough || past
        ? null
        : 'Ancora ${w.needed - count} per '
              '${w.needed == 11 ? 'fare undici' : 'esserci tutti'}';
    final names = count == 0
        ? (canStart ? 'Rispondi tu per primo.' : null)
        : others.isEmpty
        ? (past ? 'C\'eri solo tu.' : 'Ci sei solo tu.')
        : me.isNotEmpty
        ? 'Con te: ${namesInBrief(others)}'
        : '${switch ((others.length == 1, past)) {
            (true, false) => 'C\'è',
            (true, true) => 'C\'era',
            (false, false) => 'Ci sono',
            (false, true) => 'C\'erano',
          }} ${namesInBrief(others)}';
    // In Presenze lo dice già il titolo dell'elenco qui sotto.
    final waiting = !w.small || past || counts.waiting == 0
        ? null
        : '${counts.waiting} senza risposta';

    return Semantics(
      // Nella Home è il testo di un pulsante, in Presenze una riga a sé.
      container: !w.small,
      label: [
        count > 1 ? '$title$count' : title,
        if (count > 0)
          '${counts.present == 1 ? '1 presente' : '${counts.present} presenti'}'
              ', ${counts.late} in ritardo',
        ?(full ? 'Al completo' : missing),
        ?names,
        ?waiting,
      ].join('. '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text.rich(
                TextSpan(
                  text: title.toUpperCase(),
                  children: [
                    if (count > 1)
                      TextSpan(
                        text: '$count',
                        style: TextStyle(color: p.accentText),
                      ),
                  ],
                ),
                style: TextStyle(
                  fontFamily: sportFont,
                  fontWeight: FontWeight.w600,
                  fontSize: w.small ? 18 : 22,
                  letterSpacing: .4,
                  color: p.text,
                ),
              ),
              if (full)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified_rounded, size: 18, color: p.accentText),
                    const SizedBox(width: 4),
                    Text(
                      'AL COMPLETO',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.3,
                        color: p.accentText,
                      ),
                    ),
                  ],
                )
              else if (missing != null)
                Text(
                  missing,
                  style: TextStyle(fontSize: 14, color: p.textMuted),
                ),
            ],
          ),
          const SizedBox(height: 8),
          JerseyRow(
            jerseys: w.jerseys,
            party: _party,
            maxSize: w.small ? 24 : 32,
          ),
          if (w.faces && count > 0) ...[
            const SizedBox(height: 12),
            Faces([...me, ...others], what: 'presenti'),
          ],
          const SizedBox(height: 6),
          for (final text in [?names, ?waiting])
            Text(text, style: TextStyle(fontSize: 15, color: p.textSecondary)),
        ],
      ),
    );
  }
}

/// Una maglia della fila: di chi c'è, di chi arriva in ritardo o ancora vuota ([status] null).
@immutable
class Jersey {
  const Jersey(this.status, {this.mine = false});
  final AttendanceStatus? status;
  final bool mine;

  @override
  bool operator ==(Object other) =>
      other is Jersey && other.status == status && other.mine == mine;

  @override
  int get hashCode => Object.hash(status, mine);
}

/// La fila delle maglie rossonere: chi risponde "Presente" vede la sua riempirsi, con il bordo
/// d'oro. Un solo disegno, larga al massimo quanto lo spazio.
class JerseyRow extends StatefulWidget {
  const JerseyRow({
    super.key,
    required this.jerseys,
    required this.party,
    required this.maxSize,
  });
  final List<Jersey> jerseys;
  final Animation<double> party;
  final double maxSize;

  static const gap = 4.0;

  @override
  State<JerseyRow> createState() => _JerseyRowState();
}

class _JerseyRowState extends State<JerseyRow>
    with SingleTickerProviderStateMixin {
  /// Le maglie appena arrivate si gonfiano fino alla loro misura.
  late final _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  Set<int> _new = const {};

  @override
  void didUpdateWidget(covariant JerseyRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.jerseys, after = widget.jerseys;
    // Un'altra squadra o un altro giorno non è un arrivo: cambia tutta la fila.
    if (before.length != after.length) return;
    final arrived = {
      for (final (i, j) in after.indexed)
        if (j.status != null && j != before[i]) i,
    };
    if (arrived.isEmpty) return;
    _new = arrived;
    if (!MediaQuery.disableAnimationsOf(context)) {
      _pop.forward(from: 0).ignore();
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final n = widget.jerseys.length;
      final size = min(
        widget.maxSize,
        (box.maxWidth - JerseyRow.gap * (n - 1)) / n,
      );
      return SizedBox(
        height: size,
        child: CustomPaint(
          painter: _JerseyPainter(
            jerseys: widget.jerseys,
            arrived: _new,
            pop: _pop,
            party: widget.party,
            size: size,
            palette: context.pal,
          ),
        ),
      );
    },
  );
}

class _JerseyPainter extends CustomPainter {
  _JerseyPainter({
    required this.jerseys,
    required this.arrived,
    required this.pop,
    required this.party,
    required this.size,
    required this.palette,
  }) : super(repaint: Listenable.merge([pop, party]));
  final List<Jersey> jerseys;
  final Set<int> arrived;
  final Animation<double> pop, party;
  final double size;
  final AppPalette palette;

  /// La sagoma su una base di 24 per 24, con il colletto tondo.
  static final _shape = Path()
    ..moveTo(8.2, 2.6)
    ..lineTo(2.6, 5.4)
    ..lineTo(4.4, 11)
    ..lineTo(7, 10)
    ..lineTo(7, 21.4)
    ..lineTo(17, 21.4)
    ..lineTo(17, 10)
    ..lineTo(19.6, 11)
    ..lineTo(21.4, 5.4)
    ..lineTo(15.8, 2.6)
    ..cubicTo(14.9, 4.7, 9.1, 4.7, 8.2, 2.6)
    ..close();

  /// Il contorno tratteggiato di una maglia ancora vuota.
  static final _dashes = () {
    final out = Path();
    for (final metric in _shape.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 4) {
        out.addPath(metric.extractPath(d, d + 2.2), Offset.zero);
      }
    }
    return out;
  }();

  @override
  void paint(Canvas canvas, Size canvasSize) {
    final p = palette;
    final popped = Curves.easeOutBack.transform(pop.value);
    for (final (i, jersey) in jerseys.indexed) {
      // Nella festa saltano una dopo l'altra, da sinistra a destra.
      final hop = party.isAnimating
          ? sin(pi * ((party.value * 3 - i * .08).clamp(0.0, 1.0)))
          : 0.0;
      canvas
        ..save()
        ..translate(
          i * (size + JerseyRow.gap) + size / 2,
          size / 2 - hop * size * .3,
        )
        ..scale(size / 24 * (arrived.contains(i) ? .4 + .6 * popped : 1))
        ..translate(-12, -12);
      if (jersey.status == null) {
        canvas
          ..drawPath(_shape, Paint()..color = p.surfaceHigh)
          ..drawPath(
            _dashes,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = p.isDark ? p.outline : p.borderStrong,
          );
      } else {
        canvas
          ..save()
          ..clipPath(_shape)
          ..drawPath(
            _shape,
            Paint()
              ..color = jersey.status == AttendanceStatus.presente
                  ? MilanacColors.kitRed
                  : p.isDark
                  ? const Color(0xFF8A5A16)
                  : const Color(0xFFE9A23B),
          );
        for (var x = 3.0; x < 21; x += 4) {
          canvas.drawRect(
            Rect.fromLTWH(x, 0, 2, 24),
            Paint()..color = MilanacColors.ink,
          );
        }
        canvas
          ..restore()
          ..drawPath(
            _shape,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = jersey.mine ? 2.2 : 1
              ..color = jersey.mine
                  ? (p.isDark ? MilanacColors.goldLight : MilanacColors.gold)
                  : p.isDark
                  ? MilanacColors.ivory.withValues(alpha: .55)
                  : MilanacColors.ink,
          );
      }
      canvas.restore();
    }
    if (party.isAnimating) {
      final width = jerseys.length * (size + JerseyRow.gap);
      final at = Offset(width / 2 / canvasSize.width, .5);
      BurstPainter([
        for (final (i, color) in const [
          MilanacColors.gold,
          MilanacColors.kitRed,
        ].indexed)
          Burst(
            at: at,
            seconds: party.value * 1.4 - i * .1,
            color: color,
            count: 24,
            speed: 420,
            seed: 3 + i,
          ),
      ]).paint(canvas, canvasSize);
    }
  }

  @override
  bool shouldRepaint(_JerseyPainter old) =>
      old.jerseys != jerseys || old.size != size || old.palette != palette;
}
