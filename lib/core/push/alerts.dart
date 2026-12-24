import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'browser_notifications.dart';
import 'local_reminders.dart';
import 'phone_notifications.dart';
import 'push_service.dart';

/// Che cosa suona su questo dispositivo ad app chiusa. I testi dell'app promettono solo
/// questo: finché Firebase non è configurato i telefoni hanno i promemoria programmati da
/// loro; quando il server avrà il loro token i testi cambiano da soli.
enum Alerts {
  /// Niente: notifiche spente (nel telefono o nel browser), Mac, demo.
  none,

  /// I promemoria programmati sul telefono: presenze, partite e, per il Direttivo, risultati.
  phone,

  /// Tutto quello che manda il server.
  server,
}

final alertsProvider = Provider<Alerts>(
  (ref) => switch (ref.watch(phoneNotificationsProvider)) {
    PhoneNotificationStatus.unsupported =>
      ref.watch(browserNotificationsProvider) == BrowserPushStatus.on
          ? Alerts.server
          : Alerts.none,
    PhoneNotificationStatus.ask || PhoneNotificationStatus.off => Alerts.none,
    PhoneNotificationStatus.unknown || PhoneNotificationStatus.on =>
      ref.watch(serverPushActiveProvider) ? Alerts.server : Alerts.phone,
  },
);

/// Gli avvisi non esatti di Android possono tardare: "verso le", non "alle".
bool get _exact => defaultTargetPlatform == TargetPlatform.iOS;

/// Quando arrivano i promemoria delle presenze, per Impostazioni.
String attendanceReminderHint(Alerts alerts) {
  const close = 'Le risposte chiudono alle 18:30.';
  String hm((int, int) t) => '${t.$1}:${t.$2.toString().padLeft(2, '0')}';
  final [first, second] = [for (final t in attendanceReminderTimes) hm(t)];
  return switch (alerts) {
    Alerts.none => 'Prima delle 18:30, se non hai ancora risposto.',
    Alerts.phone when _exact =>
      'Se non hai ancora risposto: alle $first e alle $second. $close',
    Alerts.phone =>
      'Se non hai ancora risposto: verso le $first e le $second. $close',
    // attendance_tick sul server.
    Alerts.server =>
      'Se non hai ancora risposto: alle 18:00 e alle 18:20. $close',
  };
}

/// Quando arrivano i promemoria della partita, per Impostazioni.
String matchReminderHint(Alerts alerts) => switch (alerts) {
  Alerts.none => 'Prima della partita: quando entrare in party e in lobby.',
  Alerts.phone =>
    '${_exact ? 'Un\'ora' : 'Circa un\'ora'} prima e venti minuti prima: quando '
        'entrare in party e in lobby.',
  // match_reminders_tick sul server.
  Alerts.server => 'Trenta e dieci minuti prima: tutti in party, poi in lobby.',
};

/// Che cosa non si può spegnere, per Impostazioni, e dove si vede se qui non suona.
String alwaysOnHint(Alerts alerts, {bool direttivo = false}) {
  const always =
      'Formazione, risultati, carte speciali, regolamento e avvisi del Direttivo '
      'non si possono spegnere.';
  return switch (alerts) {
    Alerts.none => '$always Qui li vedi quando apri l\'app.',
    Alerts.phone =>
      '$always Per ora li vedi quando apri l\'app: ad app chiusa questo telefono '
          'suona solo per i promemoria di '
          '${direttivo ? 'presenze, partite e risultati' : 'presenze e partite'}.',
    Alerts.server => always,
  };
}
