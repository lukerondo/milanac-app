import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../features/auth/entry_alerts.dart';
import '../../features/calendario/club_break.dart';
import '../../features/calendario/club_event.dart';
import '../../features/calendario/events_repository.dart';
import '../../features/presenze/attendance.dart';
import '../../features/presenze/attendance_repository.dart';
import '../../features/presenze/evening.dart';
import '../../features/risultati/match.dart';
import '../../features/risultati/matches_repository.dart';
import '../auth/notify_prefs.dart';
import '../auth/profile.dart';
import '../auth/providers.dart';
import '../clock.dart';
import '../config.dart';
import '../italian_time.dart';
import 'push_service.dart';

/// Un promemoria da programmare sul telefono.
@immutable
class LocalReminder {
  const LocalReminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.route,
  });

  /// Identificativo stabile: lo stesso promemoria si riprogramma con lo stesso numero.
  final int id;

  /// Ora italiana (vedi [italianClock]) in cui deve suonare.
  final DateTime at;
  final String title;
  final String body;

  /// Sezione da aprire toccando la notifica.
  final String route;

  @override
  bool operator ==(Object other) =>
      other is LocalReminder &&
      other.id == id &&
      other.at == at &&
      other.title == title &&
      other.body == body &&
      other.route == route;

  @override
  int get hashCode => Object.hash(id, at, title, body, route);

  @override
  String toString() => 'LocalReminder($id, $at, $title)';
}

/// Orari dei promemoria sul telefono. Gli avvisi non sono esatti al minuto (Android li
/// può ritardare un poco per la batteria), quindi partono con un po' di margine rispetto
/// alla chiusura delle presenze delle 18:30.
const attendanceReminderTimes = [(17, 45), (18, 10)];

/// Quando arrivano i promemoria delle presenze, per Impostazioni: dal telefono stesso
/// (senza le notifiche dal server) o dal server (18:00 e 18:20, attendance_tick).
String attendanceReminderHint() {
  final local =
      LocalReminders.supported && !PushService.instance.serverPushActive;
  String hm((int, int) t) => '${t.$1}:${t.$2.toString().padLeft(2, '0')}';
  final times = local
      ? attendanceReminderTimes.map(hm).toList()
      : const ['18:00', '18:20'];
  return 'Se non hai ancora risposto: alle ${times.join(' e alle ')}. '
      'Le risposte chiudono alle 18:30.';
}

/// Che cosa arriva sempre, per Impostazioni. Un telefono senza le notifiche dal server
/// ([localOnly]) non può promettere gli altri avvisi ad app chiusa.
String alwaysOnHint({bool? localOnly}) {
  const always =
      'Formazione, risultati, carte speciali, regolamento e avvisi del Direttivo '
      'non si possono spegnere.';
  localOnly ??=
      LocalReminders.supported && !PushService.instance.serverPushActive;
  return localOnly
      ? '$always Per ora li vedi quando apri l\'app: ad app chiusa suonano solo i '
            'promemoria delle presenze.'
      : always;
}

/// Il lunedì e il mercoledì, dopo le partite.
const resultsReminderTime = (23, 40);
const resultsReminderDays = {DateTime.monday, DateTime.wednesday};

/// Quanti giorni avanti programmare (l'app li riprogramma a ogni apertura).
const reminderDaysAhead = 7;

/// I promemoria da programmare adesso ([now]) per [profile]:
///  - presenze: nei giorni con la serata per le sue squadre e senza ancora una risposta,
///    alle 17:45 e alle 18:10 (si spengono con "Presenze e promemoria");
///  - risultati, solo per il Direttivo: il lunedì e il mercoledì alle 23:40, tranne la sera
///    in cui i risultati sono già stati inseriti (stessa regola del server, 0043).
/// Durante una pausa del club ([breaks]) non suona niente, a meno di un evento in calendario.
List<LocalReminder> plannedReminders({
  required DateTime now,
  required Profile profile,
  required List<ClubEvent> events,
  required List<ClubBreak> breaks,
  required List<AttendanceEntry> attendance,
  required List<ClubMatch> matches,
}) {
  // Chi aspetta il Direttivo: solo il promemoria di tornare a guardare.
  if (profile.awaitingApproval) return [entryReminder(now)];
  if (!profile.isApproved) return const [];
  final clock = italianClock(now);
  final today = DateTime(clock.year, clock.month, clock.day);
  final answered = {
    for (final a in attendance)
      if (a.playerId == profile.id) a.date,
  };
  final reminders = <LocalReminder>[];
  for (var d = 0; d < reminderDaysAhead; d++) {
    final day = DateTime(today.year, today.month, today.day + d);
    final key = day.year * 10000 + day.month * 100 + day.day;

    if (profile.notifyPrefs.isOn(NotifyCategory.presenze) &&
        !answered.contains(day) &&
        eveningEvent(events, day, breaks: breaks, teams: profile.teams) !=
            null) {
      for (final (i, (h, m)) in attendanceReminderTimes.indexed) {
        final at = DateTime.utc(day.year, day.month, day.day, h, m);
        if (!at.isAfter(clock)) continue;
        reminders.add(
          LocalReminder(
            // 2026-12-24, primo promemoria: 202612240.
            id: (key * 10 + i) % 0x7fffffff,
            at: at,
            title: i == 0 ? '⚽ Ci sei stasera?' : '⏰ Presenze: ultima chiamata',
            body: i == 0
                ? 'Rispondi entro le 18:30: presente, in ritardo o assente.'
                : 'Alle 18:30 chi non ha risposto risulta assente. Segnati ora.',
            route: '/presenze',
          ),
        );
      }
    }

    if (profile.isDirettivo &&
        resultsReminderDays.contains(day.weekday) &&
        eveningEvent(events, day, breaks: breaks) != null &&
        !_resultsDone(day, events, matches)) {
      final (h, m) = resultsReminderTime;
      final at = DateTime.utc(day.year, day.month, day.day, h, m);
      if (at.isAfter(clock)) {
        final weekday = day.weekday == DateTime.monday ? 'lunedì' : 'mercoledì';
        reminders.add(
          LocalReminder(
            id: (key * 10 + 5) % 0x7fffffff,
            at: at,
            title: '🏁 Risultati di stasera',
            body:
                'Promemoria del $weekday: se avete giocato, inserisci il '
                'risultato in Partite, scheda Risultati.',
            route: '/partite?scheda=risultati',
          ),
        );
      }
    }
  }
  return reminders;
}

/// Sera con i risultati già inseriti: ogni squadra con una partita in calendario ha il suo
/// risultato; senza partite in calendario basta un risultato qualsiasi.
bool _resultsDone(
  DateTime day,
  List<ClubEvent> events,
  List<ClubMatch> matches,
) {
  bool sameDay(DateTime t) =>
      t.year == day.year && t.month == day.month && t.day == day.day;
  final played = {
    for (final m in matches)
      if (sameDay(m.playedAt) && m.outcome != MatchOutcome.daGiocare) m.team,
  };
  final scheduled = {
    for (final e in events)
      if (sameDay(e.startsAt) &&
          e.team != null &&
          (e.type == EventType.torneo || e.type == EventType.amichevole))
        e.team!,
  };
  if (scheduled.isNotEmpty) return played.containsAll(scheduled);
  return played.isNotEmpty;
}

/// Le chiamate al sistema delle notifiche (nei test si sostituiscono).
abstract class ReminderScheduler {
  Future<void> init(void Function(String route) onOpen);
  Future<void> requestPermission();
  Future<Set<int>> pendingIds();
  Future<void> cancel(int id);
  Future<void> schedule(LocalReminder r);
}

class _PluginScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();

  static const _channel = AndroidNotificationDetails(
    'promemoria_club',
    'Promemoria del club',
    channelDescription: 'Presenze da segnare e risultati da inserire.',
    importance: Importance.high,
    priority: Priority.high,
    icon: 'ic_notifica_club',
    color: Color(0xFFD4AF37),
  );

  @override
  Future<void> init(void Function(String route) onOpen) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notifica_club'),
        // Il permesso si chiede dopo, solo a chi è nel club.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) {
        final route = r.payload;
        if (route != null) onOpen(route);
      },
    );
    // App aperta toccando un promemoria.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final route = launch?.notificationResponse?.payload;
    if ((launch?.didNotificationLaunchApp ?? false) && route != null) {
      onOpen(route);
    }
  }

  @override
  Future<void> requestPermission() async {
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
  }

  @override
  Future<Set<int>> pendingIds() async => {
    for (final r in await _plugin.pendingNotificationRequests()) r.id,
  };

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> schedule(LocalReminder r) => _plugin.zonedSchedule(
    id: r.id,
    title: r.title,
    body: r.body,
    payload: r.route,
    // L'istante vero (in UTC): non serve il database dei fusi orari.
    scheduledDate: tz.TZDateTime.from(fromItalianClock(r.at), tz.UTC),
    notificationDetails: const NotificationDetails(
      android: _channel,
      iOS: DarwinNotificationDetails(),
    ),
    // Niente sveglie esatte: non servono permessi speciali (né dichiarazioni sul Play Store).
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
  );
}

/// Promemoria programmati sul telefono: funzionano anche senza le notifiche dal server
/// (Firebase non configurato), perché li fa suonare il telefono stesso. Quando le notifiche
/// dal server sono attive non servono (arriverebbero due volte) e vengono tolti.
class LocalReminders {
  LocalReminders(this._scheduler);

  /// Solo sui telefoni (Android e iPhone): nel browser e sul Mac non ci sono.
  static bool get supported =>
      !kIsWeb &&
      !AppConfig.isDemo &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  final ReminderScheduler _scheduler;
  Future<void>? _ready;
  bool _asked = false;
  List<LocalReminder>? _current;

  /// Una sincronizzazione alla volta, nell'ordine.
  Future<void> _queue = Future.value();

  Future<void> sync(List<LocalReminder> wanted) =>
      _queue = _queue.then((_) => _sync(wanted)).catchError((Object e) {
        debugPrint('Promemoria sul telefono: $e');
      });

  Future<void> _sync(List<LocalReminder> wanted) async {
    if (listEquals(_current, wanted)) return;
    await (_ready ??= _scheduler.init(PushService.instance.openRoute));
    if (wanted.isNotEmpty && !_asked) {
      _asked = true;
      await _scheduler.requestPermission();
    }
    final ids = {for (final r in wanted) r.id};
    for (final id in await _scheduler.pendingIds()) {
      if (!ids.contains(id)) await _scheduler.cancel(id);
    }
    // Riprogrammati tutti: stesso numero, eventuale testo o orario nuovo.
    for (final r in wanted) {
      await _scheduler.schedule(r);
    }
    _current = wanted;
  }
}

final localRemindersServiceProvider = Provider<LocalReminders>(
  (ref) => LocalReminders(_PluginScheduler()),
);

/// Tiene allineati i promemoria con profilo, calendario, presenze e risultati. Si ascolta
/// per tutta la vita dell'app (main.dart); si ricalcola anche al ritorno in primo piano.
final localRemindersProvider = Provider<void>((ref) {
  if (!LocalReminders.supported) return;
  final service = ref.watch(localRemindersServiceProvider);
  final profile = ref.watch(profileProvider);
  // Uscita dall'account: via tutti i promemoria di questo telefono.
  if (profile.hasValue && profile.value == null) {
    unawaited(service.sync(const []));
    return;
  }
  final me = profile.value;
  // A chi aspetta il Direttivo il permesso si chiede solo dal suo pulsante.
  if ((me?.awaitingApproval ?? false) &&
      ref.watch(entryReminderProvider).value != true) {
    return;
  }
  final events = ref.watch(eventsProvider).value;
  final breaks = ref.watch(clubBreaksProvider);
  final attendance = ref.watch(attendanceProvider).value;
  final matches = ref.watch(matchesProvider).value;
  // Dati non ancora arrivati: si lascia quello che c'è.
  if (me == null ||
      events == null ||
      breaks == null ||
      attendance == null ||
      matches == null) {
    return;
  }
  void update() => unawaited(
    service.sync(
      // Con le notifiche dal server attive i promemoria arrivano da lì.
      PushService.instance.serverPushActive
          ? const []
          : plannedReminders(
              now: ref.read(clockProvider)(),
              profile: me,
              events: events,
              breaks: breaks,
              attendance: attendance,
              matches: matches,
            ),
    ),
  );
  update();
  final lifecycle = AppLifecycleListener(onResume: update);
  ref.onDispose(lifecycle.dispose);
});
