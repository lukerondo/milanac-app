import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/push/local_reminders.dart';

/// L'avviso sul telefono quando la stanza vocale sta per farci uscire (silenzio troppo
/// lungo, rimasti soli) e l'app non è davanti agli occhi: schermo spento, altra app.
abstract class VoiceNudge {
  /// Mostra (o sostituisce) l'avviso; toccandolo si apre [route].
  Future<void> show(String title, String body, {String? route});

  Future<void> clear();
}

/// true se l'app non è in primo piano (o non si sa): è il momento dell'avviso sul telefono.
bool get voiceAppAway =>
    WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;

class _PhoneVoiceNudge implements VoiceNudge {
  // Lo stesso plugin dei promemoria, già inizializzato all'avvio ([LocalReminders]).
  final _plugin = FlutterLocalNotificationsPlugin();

  static const _id = 4130;
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'stanza_vocale_avvisi',
      'Avvisi della stanza vocale',
      channelDescription:
          'Quando stai per uscire dalla stanza vocale perché nessuno ti sente.',
      importance: Importance.high,
      priority: Priority.high,
      icon: 'ic_notifica_club',
      color: Color(0xFFD4AF37),
    ),
    iOS: DarwinNotificationDetails(),
  );

  @override
  Future<void> show(String title, String body, {String? route}) async {
    try {
      await _plugin.show(
        id: _id,
        title: title,
        body: body,
        notificationDetails: _details,
        payload: route,
      );
    } catch (e) {
      // Permesso delle notifiche negato o plugin non pronto: resta l'avviso nell'app.
      debugPrint('Avviso della stanza vocale: $e');
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _plugin.cancel(id: _id);
    } catch (_) {}
  }
}

class NoVoiceNudge implements VoiceNudge {
  const NoVoiceNudge();

  @override
  Future<void> show(String title, String body, {String? route}) async {}

  @override
  Future<void> clear() async {}
}

final voiceNudgeProvider = Provider<VoiceNudge>(
  (ref) => LocalReminders.supported ? _PhoneVoiceNudge() : const NoVoiceNudge(),
);
