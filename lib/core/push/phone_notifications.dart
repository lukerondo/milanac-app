import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../clock.dart';
import '../local_flags.dart';
import 'local_reminders.dart';

/// Le notifiche di MILANAC su questo telefono, come le vede il sistema.
enum PhoneNotificationStatus {
  /// Nel browser, sul Mac e in demo: non c'è niente da chiedere.
  unsupported,

  /// Il telefono non ha ancora risposto.
  unknown,

  /// Spente, ma mai chieste: basta un sì alla domanda del sistema.
  ask,

  /// Negate, o spente dopo: si riaccendono solo dalle impostazioni del telefono.
  off,
  on,
}

final phoneNotificationsProvider =
    NotifierProvider<PhoneNotifications, PhoneNotificationStatus>(
      PhoneNotifications.new,
    );

/// Il permesso delle notifiche del telefono, uno solo per i promemoria programmati qui e per
/// quelle del server. Non si chiede mai da solo: lo propone un foglio del club dopo la prima
/// risposta alle presenze (reminders_invite.dart) e si riaccende da Impostazioni.
class PhoneNotifications extends Notifier<PhoneNotificationStatus> {
  /// 'si' da quando la domanda del sistema è stata fatta: un no poi si cambia solo dalle
  /// impostazioni del telefono.
  static const askedKey = 'notifiche_telefono_chieste';

  /// Quando si è toccato "Non ora"; [never] dalla seconda volta.
  static const notNowKey = 'notifiche_telefono_non_ora';
  static const never = 'mai';

  /// Dopo un "Non ora" il foglio torna una volta sola, passati questi giorni.
  static const askAgainAfter = Duration(days: 7);

  static const onMessage = 'Promemoria attivi su questo telefono.';
  static const offMessage =
      'Promemoria spenti. Li riaccendi quando vuoi da Impostazioni, Notifiche.';

  ReminderScheduler get _phone => ref.read(localRemindersServiceProvider).phone;
  LocalFlags get _flags => ref.read(localFlagsProvider);

  @override
  PhoneNotificationStatus build() {
    if (!ref.watch(localRemindersSupportedProvider)) {
      return PhoneNotificationStatus.unsupported;
    }
    // Il permesso può cambiare nelle impostazioni del telefono mentre si è via.
    final lifecycle = AppLifecycleListener(onResume: refresh);
    ref.onDispose(lifecycle.dispose);
    unawaited(refresh());
    return PhoneNotificationStatus.unknown;
  }

  Future<void> refresh() async {
    try {
      final on = await _phone.enabled();
      final asked = await _flags.getString(askedKey) == 'si';
      // Chi le ha già accese (anche con una versione vecchia) ha già risposto al sistema.
      if (on && !asked) await _flags.setString(askedKey, 'si');
      if (ref.mounted) state = _status(on: on, asked: asked);
    } catch (e) {
      debugPrint('Permesso delle notifiche non letto: $e');
    }
  }

  static PhoneNotificationStatus _status({
    required bool on,
    required bool asked,
  }) => on
      ? PhoneNotificationStatus.on
      : asked
      ? PhoneNotificationStatus.off
      : PhoneNotificationStatus.ask;

  /// La domanda del sistema, dal tocco su "Attiva". Restituisce il messaggio da mostrare.
  Future<String> turnOn() async {
    var on = false;
    try {
      on = await _phone.requestPermission();
      await _flags.setString(askedKey, 'si');
    } catch (e) {
      debugPrint('Permesso delle notifiche non chiesto: $e');
    }
    if (ref.mounted) state = _status(on: on, asked: true);
    return on ? onMessage : offMessage;
  }

  /// Le notifiche di MILANAC nelle impostazioni del telefono; al ritorno si rilegge tutto.
  Future<void> openSettings() => _phone.openSettings();

  /// Se il foglio del club si può mostrare adesso: mai a chi ha già risposto al sistema, una
  /// seconda e ultima volta dopo una settimana a chi ha toccato "Non ora".
  Future<bool> get canPropose async {
    if (state != PhoneNotificationStatus.ask) return false;
    final notNow = await _flags.getString(notNowKey);
    if (notNow == null) return true;
    final day = DateTime.tryParse(notNow);
    return day != null &&
        ref.read(clockProvider)().difference(day) >= askAgainAfter;
  }

  Future<void> notNow() async => _flags.setString(
    notNowKey,
    await _flags.getString(notNowKey) == null
        ? ref.read(clockProvider)().toUtc().toIso8601String()
        : never,
  );
}
