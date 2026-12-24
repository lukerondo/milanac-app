import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/auth/providers.dart';
import '../presenze/attendance_repository.dart';

/// "Rispondi per lunedì": nei giorni di riposo, per dire già se ci si sarà la prossima
/// serata. Con la risposta data non c'è più niente da chiedere.
class RestDayAnswer extends ConsumerWidget {
  const RestDayAnswer({super.key, required this.day});

  /// Il giorno della prossima serata.
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider).value;
    final attendance = ref.watch(attendanceProvider).value;
    if (me == null ||
        attendance == null ||
        attendance.any((e) => e.playerId == me.id && e.date == day)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: FilledButton(
        onPressed: () => context.go(
          '/presenze?giorno=${DateFormat('yyyy-MM-dd').format(day)}',
        ),
        child: Text('Rispondi per ${DateFormat('EEEE', 'it').format(day)}'),
      ),
    );
  }
}
