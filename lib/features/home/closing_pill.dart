import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../presenze/attendance.dart';

/// Quanto prima della chiusura si comincia a dirlo.
const _lastHours = Duration(hours: 3);

/// "Chiude tra 2 ore", nelle ultime tre ore prima delle 18:30: per chi non ha ancora risposto.
class ClosingPill extends ConsumerStatefulWidget {
  const ClosingPill({super.key, required this.day});
  final DateTime day;

  @override
  ConsumerState<ClosingPill> createState() => _ClosingPillState();
}

class _ClosingPillState extends ConsumerState<ClosingPill> {
  Timer? _tick;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Si aggiorna ogni minuto solo mentre la Home è davanti agli occhi.
    _tick?.cancel();
    _tick = TickerMode.valuesOf(context).enabled
        ? Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}))
        : null;
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final left = attendanceDeadline(widget.day).difference(now);
    if (left <= Duration.zero || left > _lastHours) {
      return const SizedBox.shrink();
    }
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
      decoration: BoxDecoration(
        color: p.warningBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer_outlined, size: 16, color: p.warning),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              closesIn(left),
              style: TextStyle(
                color: p.warning,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Quanto manca, in poche parole: "Chiude tra 2 ore", "Chiude tra 1 h 30", "Chiude tra 5 min".
@visibleForTesting
String closesIn(Duration left) {
  // Per eccesso: a mezzo minuto dalla fine manca ancora un minuto.
  final minutes = (left.inSeconds / 60).ceil();
  final h = minutes ~/ 60, m = minutes % 60;
  return 'Chiude tra ${switch ((h, m)) {
    (0, _) => '$m min',
    (1, 0) => '1 ora',
    (_, 0) => '$h ore',
    _ => '$h h ${'$m'.padLeft(2, '0')}',
  }}';
}
