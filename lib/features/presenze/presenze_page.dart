import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/async_view.dart';
import '../../shared/column_sides.dart';
import '../../shared/member_photo.dart';
import '../../shared/ui.dart';
import '../calendario/club_break.dart';
import '../calendario/club_event.dart';
import '../calendario/events_repository.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'answer.dart';
import 'attendance.dart';
import 'attendance_repository.dart';
import 'attendance_ui.dart';
import 'evening.dart';
import 'my_answer.dart';
import 'squad_count.dart';

String _capitalized(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// Presenze: la settimana a colpo d'occhio (o il mese intero), la serata del giorno
/// scelto con la propria risposta (entro le 18:30) e chi c'è; scheda con le statistiche.
/// Le serate sono dal lunedì al venerdì: sabato e domenica solo con un evento.
class PresenzePage extends ConsumerStatefulWidget {
  const PresenzePage({super.key, this.initialDay, this.initialTab});

  /// Giorno da aprire (es. dalla notifica di un nuovo evento).
  final DateTime? initialDay;

  /// "calendario" (predefinita) oppure "statistiche".
  final String? initialTab;

  @override
  ConsumerState<PresenzePage> createState() => _PresenzePageState();
}

class _PresenzePageState extends ConsumerState<PresenzePage> {
  late DateTime _day = _dayToOpen(widget.initialDay);

  /// Quando è stato scelto [_day]: il giorno dopo, una serata passata non resta aperta.
  late DateTime _chosenOn;

  /// Un giorno della settimana (o del mese) mostrata.
  late DateTime _focused = _day;
  Team? _team;
  late int _tab = _tabOf(widget.initialTab);

  /// Il mese intero al posto della settimana.
  bool _month = false;

  static int _tabOf(String? tab) => tab == 'statistiche' ? 1 : 0;

  /// La pagina torna a oggi (vedi [_stale]) rientrando nell'app, per esempio dalla notifica
  /// delle 18:00 dopo una notte con l'app in memoria, e con l'app aperta passata la
  /// mezzanotte (controllo ogni minuto).
  AppLifecycleListener? _lifecycle;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    _chosenOn = _today;
    _lifecycle = AppLifecycleListener(onResume: _backToToday);
    _midnight = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _backToToday(),
    );
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _midnight?.cancel();
    super.dispose();
  }

  DateTime get _today => italianDay(ref.read(clockProvider)());

  /// Il giorno mostrato è passato e nessuno l'ha scelto oggi: è rimasto lì da ieri.
  bool _stale(DateTime today) =>
      _day.isBefore(today) && _chosenOn.isBefore(today);

  /// Cambia solo la pagina, non la rotta: chi in quel momento è in un'altra scheda ci resta.
  void _backToToday() {
    if (!mounted) return;
    final today = _today;
    if (_stale(today)) setState(() => _show(today));
  }

  void _show(DateTime day) {
    _day = day;
    _focused = day;
  }

  /// Il giorno chiesto dalla rotta (anche uno qualsiasi, da una notifica) dentro i limiti
  /// del calendario; senza richiesta, oggi in Italia.
  DateTime _dayToOpen(DateTime? requested) =>
      clampToCalendar(requested ?? _today, _today);

  @override
  void didUpdateWidget(covariant PresenzePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Stessa pagina, rotta cambiata (una scelta qui, la notifica di un evento o il
    // promemoria delle 18:00, che riporta a oggi).
    if (widget.initialTab != oldWidget.initialTab) {
      setState(() => _tab = _tabOf(widget.initialTab));
    }
    if (widget.initialDay != oldWidget.initialDay) {
      setState(() {
        _show(_dayToOpen(widget.initialDay));
        _chosenOn = _today;
      });
    }
  }

  /// Scheda e giorno scelti qui stanno nella rotta, come in Partite: così una notifica
  /// o un collegamento che riporta a `/presenze` cambia sempre la rotta e la pagina lo
  /// segue (con la scelta tenuta solo nella pagina, una rotta uguale non la toccava).
  void _goTo({int? tab}) {
    _backToToday();
    final query = {
      if ((tab ?? _tab) == 1) 'scheda': 'statistiche',
      // Oggi non si scrive: la pagina deve continuare a seguirlo anche domani.
      if (_day != _today) 'giorno': dateKey(_day),
    };
    context.go(
      Uri(
        path: '/presenze',
        queryParameters: query.isEmpty ? null : query,
      ).toString(),
    );
  }

  void _select(DateTime day) {
    // Anche qui, non solo nella rotta: dopo una notte la rotta può dire già quel giorno.
    setState(() {
      _show(dayOnly(day));
      _chosenOn = _today;
    });
    _goTo();
  }

  /// Avanti o indietro di una settimana (di un mese con il mese intero aperto).
  void _move(int step, DateTime today) {
    final next = _month
        ? DateTime(_focused.year, _focused.month + step, 1)
        : DateTime(_focused.year, _focused.month, _focused.day + 7 * step);
    setState(() => _focused = clampToCalendar(next, today));
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(profileProvider).value;
    final rosa = ref.watch(rosaProvider);
    final attendance = ref.watch(attendanceProvider);
    final events = ref.watch(eventsProvider).value ?? const <ClubEvent>[];
    final breaks = ref.watch(clubBreaksProvider) ?? const <ClubBreak>[];
    final now = ref.watch(clockProvider)();
    // Oggi in ora italiana, come sul server.
    final today = italianDay(now);
    // Passata la mezzanotte con la pagina aperta si va al giorno nuovo (non resta "ieri", con
    // le risposte già chiuse).
    if (_stale(today)) _show(today);
    final myTeams = me?.teams ?? const {Team.milanac};
    final canPickTeam = myTeams.length > 1 || (me?.isDirettivo ?? false);
    final team = _team ?? teamOn(events, _day, breaks: breaks, teams: myTeams);
    // Senza una squadra scelta, le settimane parlano di chi guarda.
    final shown = _team == null ? myTeams : {team};
    final teamEvents = [
      for (final e in events)
        if (e.team == null || e.team == team) e,
    ];

    final mine = {
      for (final e in attendance.value ?? const <AttendanceEntry>[])
        if (e.playerId == me?.id) e.date: e,
    };

    void retry() {
      ref.invalidate(rosaProvider);
      ref.invalidate(attendanceProvider);
    }

    return Column(
      children: [
        _Band(
          tab: _tab,
          onTab: (i) => _goTo(tab: i),
          picker: _tab != 0
              ? null
              : _DayPicker(
                  day: _day,
                  focused: _focused,
                  today: today,
                  month: _month,
                  eventsOn: (d) => [
                    for (final e in teamEvents)
                      if (isSameDay(e.startsAt, d)) e,
                  ],
                  pauseOn: (d) => breakOn(breaks, dayOnly(d), shown),
                  // In pausa le risposte date prima non contano più, a meno di un evento.
                  answerOn: (d) =>
                      eveningEvent(
                            events,
                            dayOnly(d),
                            breaks: breaks,
                            teams: shown,
                          ) ==
                          null
                      ? null
                      : mine[dayOnly(d)],
                  onDay: _select,
                  onFocus: (f) => setState(() => _focused = dayOnly(f)),
                  onMove: (step) => _move(step, today),
                  onToggleMonth: () => setState(() => _month = !_month),
                ),
        ),
        Expanded(
          child: AsyncView(
            value: rosa,
            onRetry: retry,
            data: (all) => AsyncView(
              value: attendance,
              onRetry: retry,
              data: (entries) {
                final members =
                    all
                        .where(
                          (m) =>
                              m.active &&
                              m.role != ClubRole.pending &&
                              m.teams.contains(team),
                        )
                        .toList()
                      ..sort((a, b) => a.displayName.compareTo(b.displayName));
                void onTeam(Team t) => setState(() => _team = t);
                return _tab == 0
                    ? _DayView(
                        day: _day,
                        now: now,
                        me: me,
                        team: team,
                        canPickTeam: canPickTeam,
                        onTeam: onTeam,
                        members: members,
                        entries: entries,
                        event: eveningEvent(
                          events,
                          _day,
                          breaks: breaks,
                          teams: {team},
                        ),
                        pause: breakOn(breaks, _day, {team}),
                      )
                    : _StatsView(
                        members: members,
                        entries: entries,
                        me: me,
                        now: now,
                        team: team,
                        canPickTeam: canPickTeam,
                        onTeam: onTeam,
                      );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// La fascia in alto: Calendario | Statistiche e, nel calendario, la settimana.
class _Band extends StatelessWidget {
  const _Band({required this.tab, required this.onTab, this.picker});
  final int tab;
  final ValueChanged<int> onTab;
  final Widget? picker;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return WideBand(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          children: [
            SegmentedTabs(
              labels: const ['Calendario', 'Statistiche'],
              selected: tab,
              onSelected: onTab,
            ),
            if (picker != null) ...[const SizedBox(height: 8), picker!],
          ],
        ),
      ),
    );
  }
}

/// La settimana a colpo d'occhio (oggi in evidenza, sotto ogni giorno la propria risposta e un
/// pallino: oro per le partite, chiaro per gli altri eventi); toccando il mese si apre il mese
/// intero.
class _DayPicker extends StatelessWidget {
  const _DayPicker({
    required this.day,
    required this.focused,
    required this.today,
    required this.month,
    required this.eventsOn,
    required this.pauseOn,
    required this.answerOn,
    required this.onDay,
    required this.onFocus,
    required this.onMove,
    required this.onToggleMonth,
  });
  final DateTime day;
  final DateTime focused;
  final DateTime today;
  final bool month;
  final List<ClubEvent> Function(DateTime day) eventsOn;
  final ClubBreak? Function(DateTime day) pauseOn;

  /// La propria risposta.
  final AttendanceEntry? Function(DateTime day) answerOn;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<DateTime> onFocus;
  final ValueChanged<int> onMove;
  final VoidCallback onToggleMonth;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final monday = DateTime(
      focused.year,
      focused.month,
      focused.day - (focused.weekday - 1),
    );
    final week = [
      for (var i = 0; i < 7; i++)
        DateTime(monday.year, monday.month, monday.day + i),
    ];
    final shown = month || !week.contains(day)
        ? (month ? focused : week[3])
        : day;
    final title = DateFormat('MMMM y', 'it').format(shown).toUpperCase();
    final first = calendarFirstDay;
    final last = calendarLastDay(today);
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: month ? 'Mese precedente' : 'Settimana precedente',
              icon: const Icon(Icons.chevron_left_rounded),
              color: p.text,
              onPressed: () => onMove(-1),
            ),
            Expanded(
              child: Center(
                child: Semantics(
                  button: true,
                  label: month
                      ? 'Mostra la settimana'
                      : 'Mostra il mese intero',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: onToggleMonth,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontFamily: sportFont,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 17,
                                    letterSpacing: 1,
                                    color: p.text,
                                  ),
                                ),
                              ),
                            ),
                            Icon(
                              month
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 20,
                              color: p.textMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: month ? 'Mese successivo' : 'Settimana successiva',
              icon: const Icon(Icons.chevron_right_rounded),
              color: p.text,
              onPressed: () => onMove(1),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (month)
          _MonthGrid(
            day: day,
            focused: clampToCalendar(focused, today),
            today: today,
            eventsOn: eventsOn,
            pauseOn: pauseOn,
            answerOn: answerOn,
            onDay: onDay,
            onFocus: onFocus,
          )
        else
          Row(
            children: [
              for (final (i, d) in week.indexed) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: _DayTile(
                    day: d,
                    selected: d == day,
                    isToday: d == today,
                    events: eventsOn(d),
                    paused: pauseOn(d) != null,
                    answer: answerOn(d),
                    enabled: !d.isBefore(first) && !d.isAfter(last),
                    onTap: () => onDay(d),
                  ),
                ),
              ],
            ],
          ),
      ],
    );
  }
}

/// Una risposta in una parola, per i lettori di schermo.
String _inShort(AttendanceEntry e) =>
    e.auto ? 'senza risposta' : e.status.label.toLowerCase();

/// I segni sotto un giorno: la propria risposta e il pallino di un evento (oro per le partite,
/// chiaro per il resto).
class _DaySigns extends StatelessWidget {
  const _DaySigns({required this.answer, required this.events, this.color});
  final AttendanceEntry? answer;
  final List<ClubEvent> events;

  /// Un colore solo per tutti, sul fondo del giorno scelto.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: 14,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          if (answer case final a?)
            Icon(
              answerIcon(a),
              size: 14,
              color: color ?? p.status(a.status, auto: a.auto),
              semanticLabel: _inShort(a),
            ),
          if (events.isNotEmpty)
            DecoratedBox(
              decoration: BoxDecoration(
                color:
                    color ??
                    (events.any((e) => e.type.isMatch) ? p.accentText : p.text),
                shape: BoxShape.circle,
              ),
              child: const SizedBox.square(dimension: 6),
            ),
        ],
      ),
    );
  }
}

class _DayTile extends StatelessWidget {
  const _DayTile({
    required this.day,
    required this.selected,
    required this.isToday,
    required this.events,
    required this.paused,
    required this.answer,
    required this.enabled,
    required this.onTap,
  });
  final DateTime day;
  final bool selected;
  final bool isToday;
  final List<ClubEvent> events;

  /// La squadra mostrata è in pausa.
  final bool paused;

  /// La propria risposta.
  final AttendanceEntry? answer;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final answer = this.answer;
    // Sabato e domenica senza eventi, o in pausa, non c'è la serata: il giorno resta più
    // chiaro.
    final rest =
        (paused || !isClubWeekday(day)) &&
        !events.any((e) => e.type != EventType.riunione);
    final number = selected
        ? p.onAccent
        : !enabled
        ? p.textDisabled
        : isToday
        ? p.accentText
        : rest
        ? p.textMuted
        : p.text;
    final weekday = DateFormat('E', 'it').format(day).toUpperCase();
    final label = [
      '${_capitalized(DateFormat('EEEE', 'it').format(day))} ${day.day}',
      if (isToday) 'oggi',
      if (events.any((e) => e.type.isMatch))
        'partita'
      else if (events.isNotEmpty)
        'evento',
      if (rest) paused ? 'pausa' : 'riposo',
      if (answer != null) 'tu: ${_inShort(answer)}',
    ].join(', ');
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: enabled ? onTap : null,
      excludeSemantics: true,
      child: Material(
        color: selected ? p.accent : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: isToday && !selected
              ? BorderSide(color: p.importantBorder)
              : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onTap : null,
          child: SizedBox(
            height: 64,
            // Con il testo grande si rimpicciolisce tutto insieme.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                children: [
                  Text(
                    weekday,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected ? p.onAccent : p.textMuted,
                    ),
                  ),
                  Text(
                    '${day.day}',
                    style: TextStyle(
                      fontFamily: sportFont,
                      fontWeight: FontWeight.w600,
                      fontSize: 20,
                      height: 1.15,
                      color: number,
                    ),
                  ),
                  _DaySigns(
                    answer: answer,
                    events: events,
                    color: selected ? p.onAccent : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Il mese intero (stessi colori della settimana).
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.day,
    required this.focused,
    required this.today,
    required this.eventsOn,
    required this.pauseOn,
    required this.answerOn,
    required this.onDay,
    required this.onFocus,
  });
  final DateTime day;
  final DateTime focused;
  final DateTime today;
  final List<ClubEvent> Function(DateTime day) eventsOn;
  final ClubBreak? Function(DateTime day) pauseOn;

  /// La propria risposta.
  final AttendanceEntry? Function(DateTime day) answerOn;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<DateTime> onFocus;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final dayStyle = TextStyle(color: p.text, fontWeight: FontWeight.w600);
    // Sabato e domenica non c'è la serata (solo con un evento, che ha il pallino).
    final restStyle = TextStyle(
      color: p.textMuted,
      fontWeight: FontWeight.w600,
    );
    final weekdayStyle = TextStyle(
      color: p.textMuted,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );
    return TableCalendar<ClubEvent>(
      locale: 'it',
      // Gli stessi limiti del Calendario e dell'editor degli eventi.
      firstDay: calendarFirstDay,
      lastDay: calendarLastDay(today),
      focusedDay: focused,
      currentDay: today,
      headerVisible: false,
      rowHeight: 52,
      daysOfWeekHeight: 22,
      startingDayOfWeek: StartingDayOfWeek.monday,
      // Solo lo scorrimento tra i mesi: in verticale deve scorrere la pagina.
      availableGestures: AvailableGestures.horizontalSwipe,
      availableCalendarFormats: const {CalendarFormat.month: 'Mese'},
      selectedDayPredicate: (d) => isSameDay(d, day),
      eventLoader: eventsOn,
      // I giorni di pausa, come il fine settimana.
      holidayPredicate: (d) => pauseOn(d) != null,
      onDaySelected: (selected, _) => onDay(selected),
      onPageChanged: onFocus,
      daysOfWeekStyle: DaysOfWeekStyle(
        weekdayStyle: weekdayStyle,
        weekendStyle: weekdayStyle,
      ),
      calendarStyle: CalendarStyle(
        // Sotto il cerchio resta il posto per i segni del giorno.
        cellMargin: const EdgeInsets.fromLTRB(4, 2, 4, 16),
        outsideDaysVisible: false,
        defaultTextStyle: dayStyle,
        weekendTextStyle: restStyle,
        holidayTextStyle: restStyle,
        holidayDecoration: const BoxDecoration(),
        disabledTextStyle: TextStyle(color: p.textDisabled),
        todayDecoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: p.accentText, width: 1.5),
        ),
        todayTextStyle: TextStyle(
          color: p.accentText,
          fontWeight: FontWeight.w700,
        ),
        selectedDecoration: BoxDecoration(
          color: p.accent,
          shape: BoxShape.circle,
        ),
        selectedTextStyle: TextStyle(
          color: p.onAccent,
          fontWeight: FontWeight.w700,
        ),
      ),
      calendarBuilders: CalendarBuilders(
        markerBuilder: (context, d, list) => Positioned(
          bottom: 1,
          child: _DaySigns(answer: answerOn(d), events: list),
        ),
      ),
    );
  }
}

/// Scelta della squadra (per chi è in entrambe e per il Direttivo).
class _TeamPills extends StatelessWidget {
  const _TeamPills({required this.team, required this.onTeam});
  final Team team;
  final ValueChanged<Team> onTeam;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final t in Team.values)
          FilterPill(
            label: teamTabLabel(t),
            selected: t == team,
            onTap: () => onTeam(t),
          ),
      ],
    ),
  );
}

// ------------------------------------------------------------------ la serata

class _DayView extends ConsumerWidget {
  const _DayView({
    required this.day,
    required this.now,
    required this.me,
    required this.team,
    required this.canPickTeam,
    required this.onTeam,
    required this.members,
    required this.entries,
    required this.event,
    this.pause,
  });

  final DateTime day;
  final DateTime now;
  final Profile? me;
  final Team team;
  final bool canPickTeam;
  final ValueChanged<Team> onTeam;
  final List<Member> members;
  final List<AttendanceEntry> entries;

  /// La serata del giorno; null il sabato e la domenica senza eventi, e in pausa.
  final ClubEvent? event;

  /// La pausa del club che copre il giorno.
  final ClubBreak? pause;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final event = this.event;
    // Oggi e scadenza in ora italiana, come sul server.
    final today = italianDay(now);
    final ofDay = {
      for (final e in entries.where((e) => e.date == day)) e.playerId: e,
    };
    final me = this.me;
    final mine = me == null ? null : ofDay[me.id];
    final isMember = me != null && members.any((m) => m.id == me.id);
    final isDirettivo = me?.isDirettivo ?? false;

    List<Member> withStatus(AttendanceStatus? s) => members
        .where(
          (m) =>
              s == null ? !ofDay.containsKey(m.id) : ofDay[m.id]?.status == s,
        )
        .toList();

    void openHistory(Member m) {
      // Si prende subito quello che serve per salvare: la riga può cambiare elenco
      // mentre lo storico è aperto (alle 18:30 l'assenza automatica la sposta).
      final answer = AttendanceAnswer(context, ref);
      final entry = ofDay[m.id];
      showAttendanceHistory(
        context,
        member: m,
        // Le risposte già date per i prossimi giorni non gonfiano la percentuale.
        history: historyOf(m.id, entries, today),
        mark: isDirettivo && m.id != me?.id && event != null
            ? (
                day: day,
                save: (s) => answer(
                  playerId: m.id,
                  playerName: m.displayName,
                  day: day,
                  status: s,
                  current: entry,
                  event: event,
                ),
              )
            : null,
      );
    }

    final groups = [
      ('Presenti', AttendanceStatus.presente),
      ('In ritardo', AttendanceStatus.ritardo),
      if (event != null) ('Senza risposta', null),
      ('Assenti', AttendanceStatus.assente),
    ];

    return ListView(
      key: const ValueKey('presenze-giorno'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        if (canPickTeam) _TeamPills(team: team, onTeam: onTeam),
        if (event == null)
          _RestCard(team: team, day: day, isToday: day == today, pause: pause)
        else
          _EveningCard(
            event: event,
            team: team,
            day: day,
            now: now,
            myId: isMember ? me.id : null,
            mine: mine,
          ),
        // Senza serata l'elenco serve solo se qualcuno aveva già risposto; in pausa mai.
        if (event != null || (pause == null && ofDay.isNotEmpty)) ...[
          const SizedBox(height: 16),
          Semantics(
            label: day == today ? 'Chi c\'è stasera' : 'Chi c\'è',
            container: true,
            child: AppCard(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (members.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'Nessun giocatore in ${team.label}.',
                        style: TextStyle(color: p.textMuted, fontSize: 15),
                      ),
                    )
                  else if (event != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 8, 0, 6),
                      child: SquadCount(
                        // Un'altra squadra o un altro giorno: si riparte, senza maglie che entrano.
                        key: ValueKey((team, day)),
                        team: team,
                        day: day,
                        now: now,
                        members: members,
                        answers: ofDay,
                        myId: me?.id,
                      ),
                    ),
                  for (final (title, status) in groups)
                    if (withStatus(status) case final list
                        when list.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 2),
                        child: AttendanceGroupLabel(
                          title: title,
                          count: list.length,
                          status: status,
                        ),
                      ),
                      for (final m in list)
                        AttendanceMemberRow(
                          member: m,
                          isMe: m.id == me?.id,
                          detail: ofDay[m.id] == null
                              ? null
                              : attendanceDetail(ofDay[m.id]!),
                          trailing: memberRoleLabel(m) == null
                              ? null
                              : RowTrailingText(memberRoleLabel(m)!),
                          onTap: () => openHistory(m),
                        ),
                    ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Sabato o domenica senza eventi: niente serata, niente risposte.
class _RestCard extends StatelessWidget {
  const _RestCard({
    required this.team,
    required this.day,
    required this.isToday,
    this.pause,
  });
  final Team team;
  final DateTime day;
  final bool isToday;
  final ClubBreak? pause;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final pause = this.pause;
    final label = isToday
        ? 'Oggi · ${team.label}'
        : '${DateFormat('EEEE d MMMM', 'it').format(day)} · ${team.label}';
    return AppCard(
      important: isToday,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(label, gold: isToday),
          const SizedBox(height: 2),
          Text(
            pause == null ? 'RIPOSO' : 'CLUB IN PAUSA',
            style: TextStyle(
              fontFamily: sportFont,
              fontWeight: FontWeight.w600,
              fontSize: 22,
              letterSpacing: .4,
              color: p.text,
            ),
          ),
          Text(
            pause == null
                ? 'Niente allenamento: le serate del club sono dal lunedì al '
                      'venerdì, $eveningHours. Se il Direttivo mette una partita '
                      'in calendario, si risponde qui.'
                : '${pause.reason.isEmpty ? '' : '${pause.reason}, '}'
                      '${breakDays(pause.startsOn, pause.endsOn)}. Niente '
                      'allenamento e nessuna presenza da segnare.',
            style: TextStyle(color: p.textSecondary, fontSize: 15),
          ),
        ],
      ),
    );
  }
}

/// La serata del giorno scelto: l'appuntamento e la propria risposta.
class _EveningCard extends StatelessWidget {
  const _EveningCard({
    required this.event,
    required this.team,
    required this.day,
    required this.now,
    required this.myId,
    required this.mine,
  });
  final ClubEvent event;
  final Team team;
  final DateTime day;
  final DateTime now;

  /// Chi guarda, se gioca in questa squadra (null = niente risposta da dare).
  final String? myId;
  final AttendanceEntry? mine;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final mine = this.mine;
    final today = italianDay(now);
    final isToday = day == today;
    final past = day.isBefore(today);
    final open = answersOpen(day, now);
    final tooFar = open && !canAnswer(day, now);
    final label = isToday
        ? 'Oggi · ${team.label}'
        : '${DateFormat('EEEE d MMMM', 'it').format(day)} · ${team.label}';
    final status = mine != null
        ? 'La tua risposta: ${describeAttendance(mine)}'
        : past
        ? 'Non hai risposto.'
        : tooFar
        ? 'Per questa serata è presto: si risponde per i prossimi '
              '$answerDaysAhead giorni.'
        : open
        ? 'La tua risposta, entro le $attendanceDeadlineLabel'
        : 'Non hai risposto entro le $attendanceDeadlineLabel: risulti assente.';
    final note = past
        ? 'Le serate passate non si modificano.'
        : tooFar
        ? null
        : open
        ? 'Puoi cambiarla fino alle $attendanceDeadlineLabel. Per il ritardo '
              'ti chiediamo il motivo.'
        : lateChangeOpen(day, now) && (mine?.isPresent ?? false)
        ? 'Risposte chiuse alle $attendanceDeadlineLabel. Se è cambiato '
              'qualcosa avvisa da qui: il Direttivo lo sa subito.'
        : 'Risposte chiuse alle $attendanceDeadlineLabel. Per un errore, '
              'avvisa il Direttivo.';
    return AppCard(
      important: isToday,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(label, gold: isToday),
          const SizedBox(height: 2),
          Text(
            '${event.type.label.toUpperCase()} '
            '${DateFormat('HH:mm').format(event.startsAt)}',
            style: TextStyle(
              fontFamily: sportFont,
              fontWeight: FontWeight.w600,
              fontSize: 22,
              letterSpacing: .4,
              color: p.text,
            ),
          ),
          if (event.title != event.type.label)
            Text(
              event.title,
              style: TextStyle(color: p.textSecondary, fontSize: 15),
            ),
          if (myId case final me?) ...[
            const SizedBox(height: 2),
            Text(
              status,
              style: TextStyle(color: p.textSecondary, fontSize: 15),
            ),
            const SizedBox(height: 12),
            MyAnswer(
              playerId: me,
              day: day,
              now: now,
              event: event,
              mine: mine,
            ),
            if (note != null) ...[
              const SizedBox(height: 12),
              Text(note, style: TextStyle(color: p.textMuted, fontSize: 14)),
            ],
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ statistiche

class _StatsView extends StatelessWidget {
  const _StatsView({
    required this.members,
    required this.entries,
    required this.me,
    required this.now,
    required this.team,
    required this.canPickTeam,
    required this.onTeam,
  });
  final List<Member> members;
  final List<AttendanceEntry> entries;
  final Profile? me;
  final DateTime now;
  final Team team;
  final bool canPickTeam;
  final ValueChanged<Team> onTeam;

  @override
  Widget build(BuildContext context) {
    final today = italianDay(now);
    final rows = [for (final m in members) (m, historyOf(m.id, entries, today))]
      ..sort((a, b) {
        final pa = AttendanceStats(a.$2);
        final pb = AttendanceStats(b.$2);
        final c = pb.percent.compareTo(pa.percent);
        return c != 0 ? c : pb.total.compareTo(pa.total);
      });
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        if (canPickTeam) _TeamPills(team: team, onTeam: onTeam),
        Text(
          'Ultimi $historyDays giorni: percentuale di presenze (anche in ritardo), '
          'ritardi e assenze. Le assenze automatiche contano come assenze.',
          style: TextStyle(color: context.pal.textMuted, fontSize: 14),
        ),
        const SizedBox(height: 12),
        const _Legend(),
        const SizedBox(height: 14),
        for (final (m, history) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _StatsRow(member: m, history: history, isMe: m.id == me?.id),
          ),
      ],
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({
    required this.member,
    required this.history,
    required this.isMe,
  });
  final Member member;
  final List<AttendanceEntry> history;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final stats = AttendanceStats(history);
    return AppCard(
      radius: 16,
      padding: const EdgeInsets.all(12),
      onTap: () =>
          showAttendanceHistory(context, member: member, history: history),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MemberAvatar(member: member, radius: 19),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  isMe ? '${member.displayName} (tu)' : member.displayName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${stats.percent}%',
                style: TextStyle(
                  fontFamily: sportFont,
                  fontWeight: FontWeight.w600,
                  fontSize: 22,
                  color: p.accentText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${_count(stats.present, 'volta puntuale', 'volte puntuale')}'
            '\u00a0· ${_count(stats.late, 'ritardo', 'ritardi')}'
            '\u00a0· ${_count(stats.absent, 'assenza', 'assenze')}'
            '${stats.autoAbsent > 0 ? ' (${stats.autoAbsent} senza risposta)' : ''}',
            style: TextStyle(color: p.textMuted, fontSize: 14),
          ),
          const SizedBox(height: 8),
          _HistoryStrip(history: history.take(10).toList()),
        ],
      ),
    );
  }
}

/// "1 ritardo", "2 ritardi": numero e parola non vanno a capo separati.
String _count(int n, String one, String many) =>
    '$n\u00a0${n == 1 ? one : many}';

/// Una serata in un quadratino: icona e colore insieme, si capisce anche senza distinguere il
/// rosso dal verde.
class _AnswerMark extends StatelessWidget {
  const _AnswerMark(this.status, {this.auto = false});
  final AttendanceStatus status;

  /// Assente perché non ha risposto.
  final bool auto;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: p.statusBg(auto ? null : status),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(
        auto ? noAnswerIcon : statusIcon(status),
        size: 14,
        color: p.status(status, auto: auto),
      ),
    );
  }
}

/// Che cosa vogliono dire i quadratini, una volta sola per tutta la pagina.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 8,
    children: [
      for (final (mark, label) in const [
        (_AnswerMark(AttendanceStatus.presente), 'puntuale'),
        (_AnswerMark(AttendanceStatus.ritardo), 'in ritardo'),
        (_AnswerMark(AttendanceStatus.assente), 'assente'),
        (_AnswerMark(AttendanceStatus.assente, auto: true), 'senza risposta'),
      ])
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            mark,
            Text(
              label,
              style: TextStyle(color: context.pal.textMuted, fontSize: 14),
            ),
          ],
        ),
    ],
  );
}

/// Le ultime serate, la più recente a sinistra.
class _HistoryStrip extends StatelessWidget {
  const _HistoryStrip({required this.history});
  final List<AttendanceEntry> history;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: context.pal.textMuted, fontSize: 13);
    if (history.isEmpty) return Text('Nessuno storico', style: style);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          'Ultime serate, dalla più recente: '
          '${history.map(_inShort).join(', ')}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Ultime serate', style: style),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final e in history)
                Tooltip(
                  message:
                      '${DateFormat('d/M', 'it').format(e.date)} · '
                      '${describeAttendance(e)}',
                  child: _AnswerMark(e.status, auto: e.auto),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Il giorno per cui il Direttivo segna la risposta di un altro, e come si salva.
typedef MarkAnswer = ({
  DateTime day,
  Future<void> Function(AttendanceStatus) save,
});

/// Storico di un giocatore; con [mark] il Direttivo segna la risposta per lui.
Future<void> showAttendanceHistory(
  BuildContext context, {
  required Member member,
  required List<AttendanceEntry> history,
  MarkAnswer? mark,
}) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _HistorySheet(member: member, history: history, mark: mark),
);

class _HistorySheet extends ConsumerWidget {
  const _HistorySheet({required this.member, required this.history, this.mark});
  final Member member;
  final List<AttendanceEntry> history;
  final MarkAnswer? mark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mark = this.mark;
    final p = context.pal;
    final stats = AttendanceStats(history);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Row(
            children: [
              MemberAvatar(member: member, radius: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.displayName.toUpperCase(),
                      style: TextStyle(
                        fontFamily: sportFont,
                        fontWeight: FontWeight.w600,
                        fontSize: 22,
                        letterSpacing: .4,
                        color: p.text,
                      ),
                    ),
                    Text(
                      'Storico presenze (ultimi $historyDays giorni)',
                      style: TextStyle(color: p.textMuted, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                _Pill('${stats.percent}%', 'presenze', p.accentText),
                _Pill('${stats.present}', 'puntuale', p.success),
                _Pill('${stats.late}', 'ritardi', p.warning),
                _Pill('${stats.absent}', 'assenze', p.danger),
              ],
            ),
          ),
          if (mark != null) ...[
            const SizedBox(height: 18),
            Text(
              'Segna per questo giocatore · '
              '${DateFormat('d MMMM', 'it').format(mark.day)} (Direttivo):',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            AttendanceButtons(
              selected: null,
              // Una risposta per volta, e si vede che si sta salvando.
              saving: ref.watch(
                savingAnswersProvider.select((s) => s[(member.id, mark.day)]),
              ),
              onAnswer: (s) async {
                await mark.save(s);
                // Chiuso intanto, o con il foglio del ritardo sopra: non si toglie altro.
                if (context.mounted &&
                    (ModalRoute.of(context)?.isCurrent ?? false)) {
                  Navigator.of(context).pop();
                }
              },
            ),
          ],
          const SizedBox(height: 20),
          const SectionLabel('Serate'),
          const SizedBox(height: 4),
          if (history.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Nessuna presenza registrata.',
                style: TextStyle(color: p.textMuted, fontSize: 15),
              ),
            ),
          for (final e in history)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  _AnswerMark(e.status, auto: e.auto),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _capitalized(
                            DateFormat('EEEE d MMMM yyyy', 'it').format(e.date),
                          ),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          describeAttendance(e),
                          style: TextStyle(
                            fontSize: 14,
                            color: p.status(e.status, auto: e.auto),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.value, this.label, this.color);
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: sportFont,
            fontWeight: FontWeight.w600,
            fontSize: 22,
            color: color,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: TextStyle(color: context.pal.textMuted, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}
