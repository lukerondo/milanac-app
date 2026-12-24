import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/editor_sheet.dart';
import '../../shared/ui.dart';
import '../formazione/formazione_page.dart' show formationPath;
import '../presenze/evening.dart';
import '../risultati/event_results.dart';
import '../risultati/match_editor.dart';
import '../risultati/result_ui.dart' show scoreText;
import '../risultati/versus.dart' show FixtureSummary;
import '../tornei/tournaments_repository.dart';
import 'club_event.dart';
import 'events_repository.dart';
import 'match_title.dart';

/// Il dettaglio di un evento; [page] è la pagina sotto, da cui si aprono gli altri fogli
/// quando questo si chiude.
Future<void> showEventDetails(
  BuildContext page,
  ClubEvent e, {
  required bool editable,
}) => showModalBottomSheet(
  context: page,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _EventDetails(page: page, event: e, editable: editable),
);

class _EventDetails extends ConsumerStatefulWidget {
  const _EventDetails({
    required this.page,
    required this.event,
    required this.editable,
  });
  final BuildContext page;
  final ClubEvent event;
  final bool editable;

  @override
  ConsumerState<_EventDetails> createState() => _EventDetailsState();
}

class _EventDetailsState extends ConsumerState<_EventDetails> {
  bool _deleting = false;
  String? _error;

  /// Chiude questo foglio e poi va da un'altra parte.
  void _leave(VoidCallback then) {
    Navigator.of(context).pop();
    then();
  }

  Future<bool> _confirmDelete() async {
    final e = widget.event;
    final who = e.team == null
        ? 'Tutto il club riceve'
        : 'I giocatori di ${e.team!.label} ricevono';
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text("Eliminare l'evento?"),
            content: Text(
              'Sparisce dal calendario di tutto il club.'
              '${e.warnsPlayers(ref.read(clockProvider)()) ? " $who l'avviso che è annullata." : ''}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Annulla'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.pal.danger,
                  foregroundColor: Theme.of(c).colorScheme.onError,
                ),
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Elimina'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _delete() async {
    if (!await _confirmDelete() || !mounted) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await ref.read(eventsRepositoryProvider).delete(widget.event.id);
      if (mounted) Navigator.of(context).pop();
    } catch (err) {
      if (mounted) {
        setState(() {
          _deleting = false;
          _error = friendlyError(err, action: 'Eliminazione non riuscita');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final page = widget.page, e = widget.event;
    final when = DateFormat(
      "EEEE d MMMM yyyy 'alle' HH:mm",
      'it',
    ).format(e.startsAt);
    final result = ref.watch(eventResultsProvider)[e.id];
    final now = italianClock(ref.watch(clockProvider)());
    // Due pulsanti affiancati anche a 320 punti con il testo grande.
    const narrow = EdgeInsets.symmetric(horizontal: 8);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(e.type.icon, size: 20, color: p.eventColor(e.type)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    [
                      e.type.label,
                      e.team == null ? 'Tutto il club' : e.team!.label,
                    ].join(' · ').toUpperCase(),
                    style: TextStyle(
                      color: p.eventColor(e.type),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.3,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              e.title.toUpperCase(),
              style: TextStyle(
                fontFamily: sportFont,
                fontWeight: FontWeight.w600,
                fontSize: 22,
                letterSpacing: .5,
                color: p.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${when[0].toUpperCase()}${when.substring(1)}',
              style: TextStyle(color: p.textSecondary, fontSize: 15),
            ),
            if (e.location != null && e.location!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.place_rounded, size: 18, color: p.textMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      e.location!,
                      style: TextStyle(color: p.textSecondary, fontSize: 15),
                    ),
                  ),
                ],
              ),
            ],
            if (e.description != null && e.description!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                e.description!,
                style: TextStyle(color: p.text, fontSize: 16),
              ),
            ],
            if (hasResult(result)) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () =>
                    _leave(() => page.push('/partita/${result.id}')),
                icon: const Icon(Icons.scoreboard_rounded),
                label: Text('Risultato: ${scoreText(result!)}'),
              ),
            ] else if (widget.editable && canHaveResult(e, now)) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _leave(
                  () => showMatchEditor(page, match: result, event: e),
                ),
                icon: const Icon(Icons.scoreboard_rounded),
                label: const Text('Inserisci il risultato'),
              ),
            ],
            if (e.type == EventType.torneo) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                // La formazione della squadra della partita.
                onPressed: () => _leave(() => page.push(formationPath(e.team))),
                icon: const Icon(Icons.sports_soccer_rounded),
                label: const Text('Vedi formazione'),
              ),
            ],
            if (widget.editable) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(padding: narrow),
                      onPressed: () =>
                          _leave(() => showEventEditor(page, copyOf: e)),
                      icon: const Icon(Icons.copy_rounded),
                      label: const Text('Duplica'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(padding: narrow),
                      onPressed: () =>
                          _leave(() => showEventEditor(page, event: e)),
                      icon: const Icon(Icons.edit_rounded),
                      label: const Text('Modifica'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: p.danger),
                onPressed: _deleting ? null : _delete,
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Elimina'),
              ),
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(fontSize: 15, color: p.danger),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Un evento nuovo (nel giorno [day]), la modifica di [event] o una copia di [copyOf], la
/// settimana dopo.
Future<void> showEventEditor(
  BuildContext context, {
  ClubEvent? event,
  ClubEvent? copyOf,
  DateTime? day,
}) => showEditorSheet<void>(
  context,
  builder: (_) => _EventEditor(event: event, copyOf: copyOf, day: day),
);

class _EventEditor extends ConsumerStatefulWidget {
  const _EventEditor({this.event, this.copyOf, this.day});
  final ClubEvent? event;
  final ClubEvent? copyOf;
  final DateTime? day;

  @override
  ConsumerState<_EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends ConsumerState<_EventEditor> {
  late final ClubEvent? _source = widget.event ?? widget.copyOf;
  late EventType _type = _source?.type ?? EventType.torneo;

  /// Per chi è: resta anche cambiando tipo. null = tutto il club, che per una partita vuol
  /// dire "ancora da scegliere": nessuna squadra è proposta, perché sbagliarla manda avvisi
  /// e chiede la presenza a chi non gioca.
  late Team? _team = _source?.team;

  /// Una partita in calendario scritta in un altro modo: il suo titolo resta a mano.
  late final bool _freeTitle = switch (widget.event) {
    final e? => e.type.isMatch && MatchTitle.of(e) == null,
    null => false,
  };
  final _title = TextEditingController();
  final _opponent = TextEditingController();
  final _tournament = TextEditingController();
  final _matchday = TextEditingController();
  late final _location = TextEditingController(text: _source?.location);
  late final _description = TextEditingController(text: _source?.description);

  /// Il torneo non è tra quelli in corso: si scrive.
  bool _otherTournament = false;

  /// Oggi in Italia: data e ora dell'evento sono in ora italiana, come lo vedono tutti.
  late final DateTime _today = italianDay(ref.read(clockProvider)());
  late DateTime _date;
  late TimeOfDay _time = _source == null
      ? const TimeOfDay(hour: 21, minute: 30)
      : TimeOfDay.fromDateTime(_source.startsAt);
  bool _saving = false;
  String? _error;

  /// Quello che c'è scritto adesso, per accorgersi di una modifica non salvata.
  Object _written() {
    final e = _build();
    return (e.type, e.team, e.startsAt, e.title, e.location, e.description);
  }

  late final Object _before;

  @override
  void initState() {
    super.initState();
    var day = _source?.startsAt ?? widget.day ?? _today;
    if (widget.copyOf != null) {
      // Lo stesso giorno della settimana, e mai uno già passato.
      do {
        day = DateTime(day.year, day.month, day.day + 7);
      } while (day.isBefore(_today));
    }
    _date = clampToCalendar(day, _today);
    if (_source case final e?) {
      final written = e.type.isMatch ? MatchTitle.of(e) : null;
      if (!e.type.isMatch || _freeTitle) _title.text = e.title;
      // Una copia è un'altra partita: stesso torneo, l'avversario si scrive.
      final title = widget.event == null ? written?.next : written;
      _opponent.text = title?.opponent ?? '';
      _tournament.text = title?.tournament ?? '';
      _matchday.text = title?.matchday ?? '';
    }
    _before = _written();
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _opponent,
      _tournament,
      _matchday,
      _location,
      _description,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _refresh() => setState(() => _error = null);

  /// I tornei in corso di una squadra.
  List<String> _tournamentsOf(Team? team) => [
    for (final t in ref.read(tournamentsProvider).value ?? const <Tournament>[])
      if (t.team == team && t.status != TournamentStatus.concluso)
        t.name.trim(),
  ];

  void _chooseTeam(Team? team) {
    if (team == _team) return;
    // Il torneo dell'altra squadra non vale per questa; se ne gioca uno solo, è quello.
    if (_tournament.text.isEmpty ||
        _tournamentsOf(_team).contains(_tournament.text)) {
      final all = _tournamentsOf(team);
      _tournament.text = all.length == 1 ? all.single : '';
      _otherTournament = false;
    }
    _team = team;
    _refresh();
  }

  /// L'evento come sarebbe salvato adesso.
  ClubEvent _build() => ClubEvent(
    id: widget.event?.id ?? '',
    type: _type,
    title: _type.isMatch && !_freeTitle
        ? MatchTitle(
            tournament: _tournament.text,
            matchday: _matchday.text,
            opponent: _opponent.text,
          ).compose(_type)
        : _title.text.trim(),
    // Ora italiana (vedi ClubEvent.startsAt).
    startsAt: DateTime.utc(
      _date.year,
      _date.month,
      _date.day,
      _time.hour,
      _time.minute,
    ),
    location: _location.text.trim().isEmpty ? null : _location.text.trim(),
    description: _description.text.trim().isEmpty
        ? null
        : _description.text.trim(),
    team: _team,
  );

  String? _problem(ClubEvent e) {
    if (e.type.isMatch && e.team == null) return 'Scegli la squadra che gioca.';
    if (!e.type.isMatch || _freeTitle) {
      return e.title.isEmpty ? 'Inserisci un titolo.' : null;
    }
    final opponent = MatchTitle.clean(_opponent.text);
    if (opponent.isEmpty) return "Inserisci il nome dell'avversario.";
    // Riletto dal titolo deve essere ancora lui: un "vs" scritto prima lo cambierebbe.
    return MatchTitle.of(e)?.opponent == opponent
        ? null
        : 'Togli «vs» dal torneo e dalla giornata: '
              'serve solo a riconoscere l\'avversario.';
  }

  Future<void> _save() async {
    final e = _build();
    final error = _problem(e);
    setState(() {
      _error = error;
      _saving = error == null;
    });
    if (error != null) return;
    try {
      await ref.read(eventsRepositoryProvider).save(e);
      Haptics.confirm();
      if (mounted) Navigator.of(context).pop();
    } catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyError(err, action: 'Salvataggio non riuscito');
        });
      }
    }
  }

  Future<void> _pickDate() async {
    // Gli stessi limiti del calendario e delle presenze.
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: calendarFirstDay,
      lastDate: calendarLastDay(_today),
    );
    if (d == null) return;
    _date = d;
    _refresh();
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: _time,
      helpText: 'Inizio (ora italiana)',
    );
    if (t == null) return;
    _time = t;
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final note = TextStyle(fontSize: 14, color: p.textSecondary);
    // Il menu dei tornei può arrivare dopo il modulo.
    ref.watch(tournamentsProvider);
    final match = _type.isMatch;
    return EditorSheet(
      title: widget.event == null ? 'Nuovo evento' : 'Modifica evento',
      changed: () => _written() != _before,
      saving: _saving,
      error: _error,
      fields: [
        const SectionLabel('Tipo'),
        Wrap(
          spacing: 8,
          children: [
            for (final t in EventType.values)
              ChoiceChip(
                label: Text(t.label),
                selected: _type == t,
                onSelected: (_) {
                  _type = t;
                  _refresh();
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        SectionLabel(match ? 'Chi gioca' : 'Per chi'),
        Wrap(
          spacing: 8,
          children: [
            for (final t in [if (!match) null, ...Team.values])
              ChoiceChip(
                label: Text(t == null ? 'Tutto il club' : teamTabLabel(t)),
                selected: _team == t,
                onSelected: (_) => _chooseTeam(t),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (match && !_freeTitle)
          ..._matchFields()
        else
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Titolo',
              hintText: match ? null : 'es. Allenamento schemi',
              helperText: match
                  ? 'Con «vs» prima dell\'avversario l\'app lo riconosce: '
                        'FVPA – 4ª giornata vs Real Prova.'
                  : null,
              helperMaxLines: 3,
            ),
            onChanged: (_) => _refresh(),
          ),
        const SizedBox(height: 12),
        // Alti uguale anche quando il giorno va a capo.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _PickerTile(
                  icon: Icons.event_rounded,
                  label: 'Giorno',
                  // L'anno solo se non è quello in corso: il campo è stretto.
                  value: DateFormat(
                    _date.year == _today.year ? 'EEE d MMM' : 'd MMM yyyy',
                    'it',
                  ).format(_date),
                  onTap: _pickDate,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PickerTile(
                  icon: Icons.schedule_rounded,
                  label: 'Ora italiana',
                  value: _time.format(context),
                  onTap: _pickTime,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _location,
          decoration: const InputDecoration(
            labelText: 'Luogo (facoltativo)',
            hintText: 'es. PS5, Discord',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _description,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Note (facoltative)'),
        ),
        if (match) ..._preview(p, note),
        if (widget.event?.warnsPlayers(ref.read(clockProvider)()) ?? false) ...[
          const SizedBox(height: 12),
          Text(
            'Se cambi giorno, ora, squadra o avversario, chi gioca riceve un avviso.',
            style: note,
          ),
        ],
      ],
      actions: [
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Salva evento'),
        ),
      ],
    );
  }

  /// Avversario, torneo e giornata: il titolo si compone da solo.
  List<Widget> _matchFields() {
    final running = _tournamentsOf(_team);
    final written = _tournament.text.trim();
    final other =
        _otherTournament || written.isNotEmpty && !running.contains(written);
    return [
      TextField(
        controller: _opponent,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Avversario'),
        onChanged: (_) => _refresh(),
      ),
      if (_type == EventType.torneo) ...[
        const SizedBox(height: 12),
        if (running.isNotEmpty) ...[
          DropdownButtonFormField<String?>(
            key: ValueKey((_team, other ? null : written, running.length)),
            // null = "Altro".
            initialValue: other ? null : written,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Torneo'),
            items: [
              for (final name in ['', ...running, null])
                DropdownMenuItem(
                  value: name,
                  child: Text(
                    name == null
                        ? 'Altro'
                        : name.isEmpty
                        ? 'Nessuno'
                        : name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (name) {
              _otherTournament = name == null;
              _tournament.text = name ?? '';
              _refresh();
            },
          ),
          const SizedBox(height: 12),
        ],
        if (running.isEmpty || other) ...[
          TextField(
            controller: _tournament,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: running.isEmpty
                  ? 'Torneo (facoltativo)'
                  : 'Nome del torneo',
            ),
            onChanged: (_) {
              _otherTournament = true;
              _refresh();
            },
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _matchday,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Giornata (facoltativa)',
            hintText: 'es. 4ª giornata, semifinale',
          ),
          onChanged: (_) => _refresh(),
        ),
      ],
    ];
  }

  /// La partita come la leggeranno tutti, e se la squadra quel giorno ne ha già un'altra.
  List<Widget> _preview(AppPalette p, TextStyle note) {
    final e = _build();
    final headline = matchHeadline(e, _team ?? Team.milanac);
    final opponent = headline.opponent ?? '';
    final same = (ref.watch(eventsProvider).value ?? const <ClubEvent>[])
        .where(
          (x) =>
              x.id != widget.event?.id &&
              x.type.isMatch &&
              _team != null &&
              (x.team == null || x.team == _team) &&
              DateUtils.isSameDay(x.startsAt, _date),
        )
        .firstOrNull;
    return [
      if (opponent.isNotEmpty) ...[
        const SizedBox(height: 16),
        FixtureSummary(
          team: _team,
          opponent: opponent,
          lines: [
            headline.detail ?? _type.label,
            DateFormat('EEE d MMM, HH:mm', 'it').format(e.startsAt),
          ],
        ),
      ],
      if (same != null) ...[
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_rounded, size: 20, color: p.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${_team!.label} gioca già alle '
                '${DateFormat('HH:mm').format(same.startsAt)}: '
                '${eventVersus(same)}.',
                style: note,
              ),
            ),
          ],
        ),
      ],
    ];
  }
}

/// Campo che apre una scelta (giorno, ora): come i campi di testo del tema.
class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final tile = Material(
      color: p.surfaceHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.borderStrong, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 20, color: p.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(color: p.textSecondary, fontSize: 12),
                    ),
                    Text(
                      value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Una voce sola per il lettore di schermo: "Giorno, lun 28 dic".
    return MergeSemantics(child: Semantics(button: true, child: tile));
  }
}
