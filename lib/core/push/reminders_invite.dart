import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/presenze/attendance.dart';
import '../../features/presenze/attendance_repository.dart';
import '../auth/providers.dart';
import '../clock.dart';
import '../italian_time.dart';
import '../router.dart';
import '../theme.dart';
import 'local_reminders.dart';
import 'open_route.dart';
import 'phone_notifications.dart';
import 'push_service.dart';

/// Quanto si aspetta dopo una risposta: prima il timbro ("CI SEI!") finisce.
const inviteDelay = Duration(seconds: 2);

/// Dopo una propria risposta alle presenze propone i promemoria a chi non li ha: è il momento
/// in cui si capisce a cosa servono. Si ascolta per tutta la vita dell'app (main.dart).
final remindersInviteProvider = Provider<void>((ref) {
  if (!ref.watch(localRemindersSupportedProvider)) return;
  Timer? timer;
  ref.onDispose(() => timer?.cancel());

  // Il primo elenco dopo l'accesso sono le risposte di prima, non una appena data.
  (String?, List<AttendanceEntry>)? seen;
  ref.listen(attendanceProvider, fireImmediately: true, (_, now) {
    final me = ref.read(currentUserIdProvider);
    final entries = now.value;
    if (entries == null) return;
    final before = seen;
    seen = (me, entries);
    if (me == null || before == null || before.$1 != me) return;
    final today = italianDay(ref.read(clockProvider)());
    if (!_answered(me, today, before.$2, entries)) return;
    timer?.cancel();
    timer = Timer(inviteDelay, () => unawaited(_propose(ref)));
  });
});

/// Tra [before] e [now] c'è una risposta nuova di [me], data da lui, per stasera o per un
/// giorno che viene (quelle passate possono solo essere arrivate più tardi).
bool _answered(
  String me,
  DateTime today,
  List<AttendanceEntry> before,
  List<AttendanceEntry> now,
) => now.any(
  (e) =>
      e.playerId == me &&
      !e.date.isBefore(today) &&
      !e.auto &&
      (e.setBy == null || e.setBy == me) &&
      !before.any(
        (b) => b.playerId == me && b.date == e.date && b.status == e.status,
      ),
);

Future<void> _propose(Ref ref) async {
  final phone = ref.read(phoneNotificationsProvider.notifier);
  if (!await phone.canPropose || !ref.mounted) return;
  final router = ref.read(routerProvider);
  final context = router.routerDelegate.navigatorKey.currentContext;
  // Un foglio o un'altra proposta è già aperto: si riprova alla prossima risposta.
  if (context == null || !context.mounted || !nothingAbove(router)) return;
  final yes = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const RemindersInvite(),
  );
  if (yes ?? false) {
    showAppMessage(await phone.turnOn());
  } else {
    await phone.notNow();
  }
}

/// Il foglio del club che spiega a cosa servono i promemoria, prima della domanda del
/// telefono (che si può fare una volta sola).
class RemindersInvite extends StatelessWidget {
  const RemindersInvite({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              Icons.notifications_active_rounded,
              size: 52,
              color: p.accentText,
            ),
            const SizedBox(height: 14),
            Semantics(
              header: true,
              child: Text(
                'TI AVVISIAMO PRIMA DELLE 18:30',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: sportFont,
                  fontWeight: FontWeight.w700,
                  fontSize: 24,
                  height: 1.2,
                  color: p.text,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Così non risulti assente per dimenticanza. Prima delle partite ti '
              'diciamo anche quando entrare in party e in lobby.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                height: 1.4,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Attiva i promemoria'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Non ora'),
            ),
          ],
        ),
      ),
    );
  }
}
