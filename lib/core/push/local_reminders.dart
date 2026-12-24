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
import '../../features/home/match_day.dart' show lobbyLead, partyLead;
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
import '../teams.dart';
import 'phone_notifications.dart';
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

/// Orari dei promemoria delle presenze su questo telefono, prima della chiusura delle 18:30.
/// Quelli di Android non sono esatti (per la batteria possono tardare anche di un'ora):
/// partono presto, così arrivano comunque in tempo. Quelli di iPhone sono puntuali.
List<(int, int)> get attendanceReminderTimes =>
    defaultTargetPlatform == TargetPlatform.iOS
    ? const [(17, 45), (18, 10)]
    : const [(17, 0), (17, 30)];

/// Quanto prima di una partita suona il telefono: mezz'ora prima di entrare in party e dieci
/// minuti prima della lobby ([partyLead], [lobbyLead]), il tempo di accendere la console.
const matchReminderLeads = (
  party: Duration(minutes: 60),
  lobby: Duration(minutes: 20),
);

/// Il lunedì e il mercoledì, dopo le partite.
const resultsReminderTime = (23, 40);
const resultsReminderDays = {DateTime.monday, DateTime.wednesday};

/// Quanti giorni avanti programmare (l'app li riprogramma a ogni apertura), senza contare
/// quelli di pausa: così il telefono suona anche la sera in cui si riprende, per chi durante
/// la pausa non ha aperto l'app.
const reminderDaysAhead = 14;

/// Le pause durano al massimo cento giorni.
const _reminderHorizon = 120;

/// Quanti promemoria al massimo: iPhone ne tiene in attesa 64 per app e butta gli altri.
const maxReminders = 60;

/// I numeri dei promemoria delle partite di una sera (party e lobby), dalla prima alla
/// terza. Lo 0 e l'1 sono delle presenze, il 5 dei risultati.
const _matchIds = [(2, 3), (6, 7), (8, 9)];

/// I promemoria da programmare adesso ([now]) per [profile], dal più vicino:
///  - presenze: nei giorni con la serata per le sue squadre e senza ancora una risposta,
///    agli orari di [attendanceReminderTimes] (si spengono con "Presenze e promemoria");
///  - partite della sua squadra, quando entrare in party e in lobby ([matchReminderLeads]),
///    tranne la sera in cui ha già detto che non c'è (si spengono con "Promemoria partita");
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
  final answers = {
    for (final a in attendance)
      if (a.playerId == profile.id) a.date: a.status,
  };
  final reminders = <LocalReminder>[];
  void add(int id, DateTime at, String title, String body, String route) {
    if (!at.isAfter(clock)) return;
    reminders.add(
      LocalReminder(
        // Il numero di Android sta in 31 bit.
        id: id % 0x7fffffff,
        at: at,
        title: title,
        body: body,
        route: route,
      ),
    );
  }

  var left = reminderDaysAhead;
  for (var d = 0; left > 0 && d < _reminderHorizon; d++) {
    final day = DateTime(today.year, today.month, today.day + d);
    if (breakOn(breaks, day, profile.teams) == null) left--;
    // 24 dicembre 2026, primo promemoria: 202612240.
    final key = (day.year * 10000 + day.month * 100 + day.day) * 10;

    if (profile.notifyPrefs.isOn(NotifyCategory.presenze) &&
        !answers.containsKey(day) &&
        eveningEvent(events, day, breaks: breaks, teams: profile.teams) !=
            null) {
      for (final (i, (h, m)) in attendanceReminderTimes.indexed) {
        add(
          key + i,
          DateTime.utc(day.year, day.month, day.day, h, m),
          i == 0 ? '⚽ Ci sei stasera?' : '⏰ Presenze: ultima chiamata',
          // "Se non hai ancora risposto": il telefono non sa di una risposta data altrove.
          i == 0
              ? 'Se non hai ancora risposto, fallo entro le 18:30: presente, in '
                    'ritardo o assente.'
              : 'Alle 18:30 chi non ha risposto risulta assente.',
          '/presenze',
        );
      }
    }

    if (profile.notifyPrefs.isOn(NotifyCategory.partite) &&
        answers[day] != AttendanceStatus.assente) {
      final evening =
          events
              .where(
                (e) =>
                    e.type.isMatch &&
                    e.concerns(profile.teams) &&
                    _sameDay(e.startsAt, day),
              )
              .toList()
            ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
      for (final (i, e) in evening.take(_matchIds.length).indexed) {
        final (partyId, lobbyId) = _matchIds[i];
        final party = _hm(e.startsAt.subtract(partyLead));
        final lobby = _hm(e.startsAt.subtract(lobbyLead));
        final match = _matchName(e);
        add(
          key + partyId,
          e.startsAt.subtract(matchReminderLeads.party),
          '⚽ In party alle $party',
          '$match: in lobby alle $lobby, si gioca alle ${_hm(e.startsAt)}.',
          '/',
        );
        add(
          key + lobbyId,
          e.startsAt.subtract(matchReminderLeads.lobby),
          '🎮 In lobby alle $lobby',
          '$match: si gioca alle ${_hm(e.startsAt)}.',
          '/',
        );
      }
    }

    if (profile.isDirettivo &&
        resultsReminderDays.contains(day.weekday) &&
        eveningEvent(events, day, breaks: breaks) != null &&
        !_resultsDone(day, events, matches)) {
      final (h, m) = resultsReminderTime;
      final weekday = day.weekday == DateTime.monday ? 'lunedì' : 'mercoledì';
      add(
        key + 5,
        DateTime.utc(day.year, day.month, day.day, h, m),
        '🏁 Risultati di stasera',
        'Promemoria del $weekday: se avete giocato, inserisci il risultato in '
            'Partite, scheda Risultati.',
        '/partite?scheda=risultati',
      );
    }
  }
  reminders.sort((a, b) => a.at.compareTo(b.at));
  return reminders.take(maxReminders).toList();
}

bool _sameDay(DateTime t, DateTime day) =>
    t.year == day.year && t.month == day.month && t.day == day.day;

String _hm(DateTime t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}';

/// "Stasera contro Atletico Virtuale"; senza avversario nel titolo, "Stasera, FVPA – 1ª
/// giornata". Una partita del pomeriggio non è "stasera", una dopo mezzanotte sì.
String _matchName(ClubEvent e) {
  final hour = e.startsAt.hour;
  final when = hour >= 18 || hour < 6 ? 'Stasera' : 'Oggi';
  final opponent = matchHeadline(e, e.team ?? Team.milanac).opponent;
  return opponent == null ? '$when, ${e.title}' : '$when contro $opponent';
}

/// Sera con i risultati già inseriti: ogni squadra con una partita in calendario ha il suo
/// risultato; senza partite in calendario basta un risultato qualsiasi.
bool _resultsDone(
  DateTime day,
  List<ClubEvent> events,
  List<ClubMatch> matches,
) {
  final played = {
    for (final m in matches)
      if (_sameDay(m.playedAt, day) && m.outcome != MatchOutcome.daGiocare)
        m.team,
  };
  final scheduled = {
    for (final e in events)
      if (_sameDay(e.startsAt, day) && e.team != null && e.type.isMatch)
        e.team!,
  };
  if (scheduled.isNotEmpty) return played.containsAll(scheduled);
  return played.isNotEmpty;
}

/// Le chiamate al sistema delle notifiche (nei test si sostituiscono).
abstract class ReminderScheduler {
  Future<void> init(void Function(String route) onOpen);

  /// Il telefono fa suonare le notifiche di MILANAC?
  Future<bool> enabled();

  /// La richiesta del sistema: true se l'utente dice di sì (o l'aveva già detto).
  Future<bool> requestPermission();

  /// Le notifiche di MILANAC nelle impostazioni del telefono.
  Future<void> openSettings();
  Future<Set<int>> pendingIds();
  Future<void> cancel(int id);
  Future<void> schedule(LocalReminder r);
}

class _PluginScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  static const _channel = AndroidNotificationDetails(
    'promemoria_club',
    'Promemoria del club',
    channelDescription: 'Presenze da segnare, partite e risultati da inserire.',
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
        // Il permesso si chiede dopo, spiegando a cosa serve (PhoneNotifications).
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
  Future<bool> enabled() async =>
      await _android?.areNotificationsEnabled() ??
      (await _ios?.checkPermissions())?.isEnabled ??
      false;

  @override
  Future<bool> requestPermission() async =>
      await _android?.requestNotificationsPermission() ??
      await _ios?.requestPermissions(alert: true, badge: true, sound: true) ??
      false;

  @override
  Future<void> openSettings() async {
    await _android?.openAppNotificationSettings();
    await _ios?.openAppNotificationSettings();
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
/// dal server arrivano davvero su questo telefono non servono (suonerebbero due volte) e
/// vengono tolti.
class LocalReminders {
  LocalReminders(this.phone);

  /// Quelli veri, sul telefono.
  LocalReminders.device() : this(_PluginScheduler());

  /// Solo sui telefoni (Android e iPhone): nel browser e sul Mac non ci sono.
  static bool get supported =>
      !kIsWeb &&
      !AppConfig.isDemo &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  final ReminderScheduler phone;
  Future<void>? _ready;
  List<LocalReminder>? _current;

  /// Una sincronizzazione alla volta, nell'ordine.
  Future<void> _queue = Future.value();

  /// Collega i tocchi sulle notifiche; prima della prima pagina, così la sezione di quella
  /// che ha aperto l'app si sa subito. Se non riesce si riprova alla prossima programmazione.
  Future<void> start() async {
    if (!supported) return;
    try {
      await _init().timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('Promemoria sul telefono: $e');
    }
  }

  Future<void> _init() => _ready ??= phone
      .init(PushService.instance.openRoute)
      .catchError((Object e, StackTrace s) {
        _ready = null;
        Error.throwWithStackTrace(e, s);
      });

  Future<void> sync(List<LocalReminder> wanted) =>
      _queue = _queue.then((_) => _sync(wanted)).catchError((Object e) {
        debugPrint('Promemoria sul telefono: $e');
      });

  Future<void> _sync(List<LocalReminder> wanted) async {
    if (listEquals(_current, wanted)) return;
    await _init();
    final ids = {for (final r in wanted) r.id};
    for (final id in await phone.pendingIds()) {
      if (!ids.contains(id)) await phone.cancel(id);
    }
    // Riprogrammati tutti: stesso numero, eventuale testo o orario nuovo.
    for (final r in wanted) {
      await phone.schedule(r);
    }
    _current = wanted;
  }
}

/// Se questo dispositivo può programmare i promemoria (nei test si accende).
final localRemindersSupportedProvider = Provider<bool>(
  (_) => LocalReminders.supported,
);

final localRemindersServiceProvider = Provider<LocalReminders>(
  (_) => LocalReminders.device(),
);

/// Tiene allineati i promemoria con profilo, calendario, presenze e risultati. Si ascolta
/// per tutta la vita dell'app (main.dart); si ricalcola anche al ritorno in primo piano
/// ([clockProvider]).
final localRemindersProvider = Provider<void>((ref) {
  if (!ref.watch(localRemindersSupportedProvider)) return;
  final service = ref.watch(localRemindersServiceProvider);
  final profile = ref.watch(profileProvider);
  // Uscita dall'account: via tutti i promemoria di questo telefono. Aprire l'app senza rete
  // non è un'uscita: il profilo non arriva, e i promemoria tolti qui non tornerebbero.
  final signedOut =
      ref.watch(accountKnownProvider) &&
      !profile.isLoading &&
      !profile.hasError &&
      profile.value == null;
  // Con le notifiche dal server attive arrivano da lì.
  if (signedOut || ref.watch(serverPushActiveProvider)) {
    unawaited(service.sync(const []));
    return;
  }
  // Senza permesso iPhone li rifiuta: si programmano appena arriva.
  if (ref.watch(phoneNotificationsProvider) != PhoneNotificationStatus.on) {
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
  unawaited(
    service.sync(
      plannedReminders(
        now: ref.watch(clockProvider)(),
        profile: me,
        events: events,
        breaks: breaks,
        attendance: attendance,
        matches: matches,
      ),
    ),
  );
});
