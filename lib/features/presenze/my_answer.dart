import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../calendario/club_event.dart';
import 'answer.dart';
import 'attendance.dart';
import 'attendance_ui.dart';

/// La propria risposta per una serata, uguale in Home e in Presenze: i tre pulsanti (quello
/// toccato gira mentre salva), poi il motivo e "Annulla" per chi si è segnato assente e, dopo le
/// 18:30, "Non vengo più" per chi aveva detto di esserci.
class MyAnswer extends ConsumerWidget {
  const MyAnswer({
    super.key,
    required this.playerId,
    required this.day,
    required this.now,
    required this.event,
    required this.mine,
  });
  final String playerId;
  final DateTime day;
  final DateTime now;
  final ClubEvent event;
  final AttendanceEntry? mine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = this.mine;
    final key = (playerId, day);
    final saving = ref.watch(savingAnswersProvider.select((s) => s[key]));
    final undo = ref.watch(undoAbsenceProvider);
    final open = canAnswer(day, now);
    final absent = mine != null && mine.status == AttendanceStatus.assente;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AttendanceButtons(
          selected: mine?.status,
          saving: saving,
          onAnswer: open
              ? (s) => answerAttendance(
                  context,
                  ref,
                  playerId: playerId,
                  day: day,
                  status: s,
                  current: mine,
                  event: event,
                )
              : null,
        ),
        if (open && absent && saving == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: () =>
                      AttendanceAnswer(context, ref).addReason(mine),
                  icon: const Icon(Icons.edit_note_rounded),
                  label: Text(
                    mine.note == null
                        ? 'Aggiungi il motivo'
                        : 'Cambia il motivo',
                  ),
                ),
                if (undo?.key == key)
                  TextButton.icon(
                    onPressed: () =>
                        AttendanceAnswer(context, ref).undo(mine, undo?.before),
                    icon: const Icon(Icons.undo_rounded),
                    label: const Text('Annulla'),
                  ),
              ],
            ),
          ),
        if (lateChangeOpen(day, now) && (mine?.isPresent ?? false))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              onPressed: () =>
                  AttendanceAnswer(context, ref).changeTonight(mine!),
              icon: const Icon(Icons.person_off_rounded),
              label: const Text('Non vengo più'),
            ),
          ),
      ],
    );
  }
}
