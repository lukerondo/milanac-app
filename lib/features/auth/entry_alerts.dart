import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/italian_time.dart';
import '../../core/push/browser_notifications.dart';
import '../../core/push/local_reminders.dart';
import '../../core/push/push_service.dart';
import '../../core/theme.dart';
import 'gate_ui.dart';

/// Il promemoria sul telefono di chi aspetta il Direttivo: domani alle 19, ora italiana. Il
/// server ai telefoni di chi non è ancora nel club non scrive. Si sposta a ogni apertura e
/// sparisce appena si è dentro (local_reminders.dart).
LocalReminder entryReminder(DateTime now) {
  final clock = italianClock(now);
  return LocalReminder(
    // Gli altri promemoria hanno il giorno nel numero: 1 è libero.
    id: 1,
    at: DateTime.utc(clock.year, clock.month, clock.day + 1, 19),
    title: '⚽ Sei dentro?',
    body: 'Apri l\'app e guarda se il Direttivo ti ha accettato.',
    route: '/',
  );
}

/// Se questo telefono può far suonare il promemoria; null dove non esiste (browser, Mac,
/// demo).
final entryReminderProvider = AsyncNotifierProvider<EntryReminder, bool?>(
  EntryReminder.new,
);

class EntryReminder extends AsyncNotifier<bool?> {
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool?> build() async => LocalReminders.supported
      ? await _android?.areNotificationsEnabled() ??
            (await _ios?.checkPermissions())?.isEnabled ??
            false
      : null;

  /// La domanda del telefono, dal tocco sul pulsante: true se ora può suonare.
  Future<bool> turnOn() async {
    final on =
        await _android?.requestNotificationsPermission() ??
        await _ios?.requestPermissions(alert: true, badge: true, sound: true) ??
        false;
    if (ref.mounted) state = AsyncData(on);
    return on;
  }
}

/// "Avvisami quando mi accettano", solo dove un avviso arriva davvero: nel browser la
/// notifica del server, sul telefono il promemoria di domani. Altrove non c'è.
class EntryAlert extends ConsumerStatefulWidget {
  const EntryAlert({super.key});

  @override
  ConsumerState<EntryAlert> createState() => _EntryAlertState();
}

class _EntryAlertState extends ConsumerState<EntryAlert> {
  /// La chiave del club è stata letta: il browser fa la domanda solo dentro al tocco, quindi
  /// prima il pulsante non funzionerebbe.
  bool _ready = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(browserNotificationsProvider.notifier).sync(propose: false).then(
        (_) {
          if (mounted) setState(() => _ready = true);
        },
      ),
    );
  }

  Future<void> _turnOn(Future<String?> Function() ask) async {
    setState(() => _busy = true);
    try {
      final problem = await ask();
      if (problem != null) showAppMessage(problem);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askPhone() async {
    var on = false;
    try {
      on = await ref.read(entryReminderProvider.notifier).turnOn();
    } catch (e) {
      debugPrint('Permesso delle notifiche non chiesto: $e');
    }
    return on
        ? null
        : 'Le notifiche di MILANAC sono spente: si accendono dalle impostazioni del '
              'telefono.';
  }

  @override
  Widget build(BuildContext context) {
    final browser = ref.watch(browserNotificationsProvider);
    final reminder = ref.watch(entryReminderProvider).value;
    return switch ((browser, reminder)) {
      (BrowserPushStatus.on, _) => const _AlertSet(
        'Appena ti accettano ti arriva una notifica in questo browser.',
      ),
      (BrowserPushStatus.off, _) when _ready => PrimaryButton(
        label: 'Avvisami quando mi accettano',
        busy: _busy,
        onPressed: () =>
            _turnOn(ref.read(browserNotificationsProvider.notifier).turnOn),
      ),
      (_, true) => const _AlertSet(
        'Domani alle 19 il telefono ti ricorda di guardare.',
      ),
      (_, false) => PrimaryButton(
        label: 'Ricordamelo domani',
        busy: _busy,
        onPressed: () => _turnOn(_askPhone),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class _AlertSet extends StatelessWidget {
  const _AlertSet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.notifications_active_rounded, size: 20, color: p.accentText),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text,
            style: TextStyle(fontSize: 15, height: 1.35, color: p.text),
          ),
        ),
      ],
    );
  }
}
