import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../core/theme.dart';
import '../walkout/walkout_fx.dart';
import 'attendance.dart';

/// La risposta salvata, festeggiata come in FC: un timbro al centro dello schermo con la
/// scelta e, per chi c'è, scintille e serate di fila. Dura un attimo e non blocca niente:
/// i tocchi passano sotto. Con le animazioni spente nel telefono non compare (la scelta si
/// vede già sul pulsante); per chi usa il lettore di schermo c'è l'annuncio.
void showAnswerStamp(
  OverlayState overlay, {
  required AttendanceStatus status,
  required String arrivalTime,
  required int streak,
}) {
  final view = View.maybeOf(overlay.context);
  final (title, detail) = _words(status, arrivalTime, streak);
  if (view != null) {
    SemanticsService.sendAnnouncement(
      view,
      ['Risposta salvata', title, ?detail].join('. '),
      TextDirection.ltr,
    ).ignore();
  }
  if (MediaQuery.maybeDisableAnimationsOf(overlay.context) ?? false) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => AnswerStamp(
      status: status,
      title: title,
      detail: detail,
      onDone: () {
        entry
          ..remove()
          ..dispose();
      },
    ),
  );
  overlay.insert(entry);
}

(String, String?) _words(AttendanceStatus status, String time, int streak) =>
    switch (status) {
      AttendanceStatus.presente => (
        'CI SEI!',
        streak >= 2 ? '$streak serate di fila' : null,
      ),
      AttendanceStatus.ritardo => (
        'ARRIVI ALLE $time',
        streak >= 2 ? '$streak serate di fila' : null,
      ),
      AttendanceStatus.assente => ('ASSENTE', 'Alla prossima serata'),
    };

class AnswerStamp extends StatefulWidget {
  const AnswerStamp({
    super.key,
    required this.status,
    required this.title,
    required this.onDone,
    this.detail,
  });
  final AttendanceStatus status;
  final String title;
  final String? detail;
  final VoidCallback onDone;

  static const duration = Duration(milliseconds: 1500);

  @override
  State<AnswerStamp> createState() => _AnswerStampState();
}

class _AnswerStampState extends State<AnswerStamp>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: AnswerStamp.duration,
  );

  /// Il timbro cade (grande, poi a misura), resta un attimo e svanisce.
  late final _scale = CurvedAnimation(
    parent: _c,
    curve: const Interval(0, .26, curve: Curves.easeOutBack),
  );
  late final _in = CurvedAnimation(parent: _c, curve: const Interval(0, .1));
  late final _out = CurvedAnimation(
    parent: _c,
    curve: const Interval(.8, 1, curve: Curves.easeIn),
  );

  @override
  void initState() {
    super.initState();
    _c
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone();
      })
      ..forward();
  }

  @override
  void dispose() {
    _scale.dispose();
    _in.dispose();
    _out.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Sempre su fondo scuro, quindi i colori del tema scuro.
    const p = AppPalette.dark;
    final (color, icon) = switch (widget.status) {
      AttendanceStatus.presente => (p.success, Icons.check_rounded),
      AttendanceStatus.ritardo => (p.warning, Icons.schedule_rounded),
      AttendanceStatus.assente => (p.danger, Icons.close_rounded),
    };
    final sparks = widget.status != AttendanceStatus.assente;
    final stamp = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: MilanacColors.black,
            border: Border.all(color: color, width: 4),
            boxShadow: [
              BoxShadow(color: color.withValues(alpha: .45), blurRadius: 34),
            ],
          ),
          child: Icon(icon, size: 60, color: color),
        ),
        const SizedBox(height: 14),
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: sportFont,
            fontSize: 38,
            height: 1.1,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
            color: MilanacColors.ivory,
            shadows: [Shadow(blurRadius: 18, color: Colors.black)],
          ),
        ),
        if (widget.detail case final detail?)
          Text(
            detail,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: bodyFont,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: MilanacColors.goldLight,
              shadows: [Shadow(blurRadius: 14, color: Colors.black)],
            ),
          ),
      ],
    );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          // Il testo grande del telefono non deve far uscire il timbro dallo schermo.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: AnimatedBuilder(
              animation: _c,
              child: stamp,
              builder: (context, child) {
                final seconds = _c.value * 1.5;
                return Opacity(
                  opacity: (_in.value * (1 - _out.value)).clamp(0.0, 1.0),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            radius: .9,
                            colors: [Color(0xE60B0B0C), Color(0x8C0B0B0C)],
                          ),
                        ),
                      ),
                      if (sparks)
                        CustomPaint(
                          painter: BurstPainter([
                            Burst(
                              at: const Offset(.5, .43),
                              seconds: seconds - .16,
                              color: MilanacColors.goldLight,
                              count: 44,
                              speed: 430,
                              ring: true,
                            ),
                            Burst(
                              at: const Offset(.5, .43),
                              seconds: seconds - .24,
                              color: MilanacColors.kitRed,
                              count: 30,
                              speed: 330,
                              seed: 7,
                            ),
                          ]),
                        ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Transform.scale(
                            scale: 1.7 - .7 * _scale.value,
                            child: child,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
