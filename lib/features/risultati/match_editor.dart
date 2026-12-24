import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/profile.dart';
import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/editor_sheet.dart';
import '../../shared/ui.dart';
import '../calendario/club_event.dart';
import '../calendario/match_title.dart';
import '../carta/card_stats.dart';
import '../formazione/formation_repository.dart';
import '../formazione/modules.dart';
import '../presenze/evening.dart' show matchHeadline;
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import '../tornei/tournaments_repository.dart';
import 'event_results.dart';
import 'goals_editor.dart';
import 'match.dart';
import 'matches_repository.dart';
import 'opponent_crest.dart';
import 'result_poster.dart';

/// Il risultato si scrive per intero o per niente: con un solo punteggio la partita
/// resterebbe "da giocare" (niente notifica, niente carte). null = va bene.
String? resultError(int? goalsFor, int? goalsAgainst) =>
    (goalsFor == null) == (goalsAgainst == null)
    ? null
    : 'Inserisci entrambi i punteggi, oppure lasciali vuoti '
          'se la partita non è ancora stata giocata.';

/// Scrive o corregge ([match]) una partita. Da un evento ([event]) il modulo è già
/// compilato; senza, propone le partite in calendario ancora senza risultato. Al primo
/// risultato si apre la locandina da condividere.
Future<void> showMatchEditor(
  BuildContext context, {
  ClubMatch? match,
  ClubEvent? event,
}) async {
  final played = await showEditorSheet<ClubMatch>(
    context,
    builder: (_) => _MatchEditor(match: match, event: event),
  );
  if (played != null && context.mounted) {
    await openResultPoster(context, played, saved: true);
  }
}

/// Il risultato di una partita in calendario: se è già stata aperta senza punteggio si
/// completa quella.
Future<void> showEventResultEditor(
  BuildContext context,
  WidgetRef ref,
  ClubEvent event,
) => showMatchEditor(
  context,
  match: ref.read(eventResultsProvider)[event.id],
  event: event,
);

class _MatchEditor extends ConsumerStatefulWidget {
  const _MatchEditor({this.match, this.event});
  final ClubMatch? match;
  final ClubEvent? event;

  @override
  ConsumerState<_MatchEditor> createState() => _MatchEditorState();
}

class _MatchEditorState extends ConsumerState<_MatchEditor> {
  /// Le partite in calendario tra cui scegliere, se non si arriva già da una.
  late final List<ClubEvent> _waiting =
      widget.match == null && widget.event == null
      ? ref.read(missingResultsProvider)
      : const [];

  /// La partita del calendario di cui si scrive il risultato (null = scritta a mano).
  ClubEvent? _event;

  late MatchKind _kind = widget.match?.kind ?? MatchKind.torneo;

  /// null finché non si sa: un evento di tutto il club non dice quale squadra gioca.
  late Team? _team = widget.match?.team ?? Team.milanac;
  late String? _tournamentId = widget.match?.tournamentId;

  /// Il torneo scelto a mano: altrimenti è quello scritto in "Torneo / giornata".
  late bool _tournamentChosen = widget.match != null;
  late String? _goalkeeperId = widget.match?.goalkeeperId;
  late bool _home = widget.match?.home ?? true;

  /// Giorno e ora italiani della partita.
  late DateTime _date = widget.match?.playedAt ?? _lastEvening();
  late final _opponent = TextEditingController(text: widget.match?.opponent);
  late final _competition = TextEditingController(
    text: widget.match?.competition,
  );
  late final _for = TextEditingController(
    text: widget.match?.goalsFor?.toString(),
  );
  late final _against = TextEditingController(
    text: widget.match?.goalsAgainst?.toString(),
  );
  late final _goals = MatchGoals(widget.match);
  late final _notes = TextEditingController(text: widget.match?.notes);

  /// I campi della partita sono aperti; altrimenti c'è solo il riassunto, e si va dritti
  /// al punteggio.
  late bool _open;
  bool _saving = false;
  String? _error;

  /// Quello che c'è scritto adesso, per accorgersi di una modifica non salvata.
  Object _written() => (
    (_team, _kind, _date, _home, _goalkeeperId),
    (_tournamentChosen ? _tournamentId : null),
    (_opponent.text.trim(), _competition.text.trim(), _notes.text.trim()),
    (_for.text, _against.text),
    _goals.written(_goalsFor ?? 0, _goalsAgainst ?? 0),
  );
  late Object _before;

  /// Le 21:30 della serata appena finita, anche se è già passata mezzanotte.
  DateTime _lastEvening() {
    final day = italianDay(
      ref.read(clockProvider)().subtract(const Duration(hours: 6)),
    );
    return DateTime.utc(day.year, day.month, day.day, 21, 30);
  }

  int? get _goalsFor => int.tryParse(_for.text.trim());
  int? get _goalsAgainst => int.tryParse(_against.text.trim());

  @override
  void initState() {
    super.initState();
    if (widget.match == null) {
      _fill(widget.event ?? _waiting.firstOrNull);
    } else {
      _event = widget.event;
      _open = _opponent.text.isEmpty;
    }
    _before = _written();
    // Marcatori e minuti seguono il risultato mentre si scrive.
    for (final c in [_for, _against]) {
      c.addListener(_refresh);
    }
  }

  void _refresh() => setState(() => _error = null);

  /// Compila la partita da quella in calendario (null = si scrive a mano). Un titolo senza
  /// "vs" non dice l'avversario: si scrive.
  void _fill(ClubEvent? e) {
    final headline = e == null
        ? null
        : matchHeadline(e, e.team ?? Team.milanac);
    _event = e;
    _changeTeam(e == null ? Team.milanac : e.team);
    _kind = e?.type == EventType.amichevole
        ? MatchKind.amichevole
        : MatchKind.torneo;
    _opponent.text = headline?.opponent ?? '';
    _competition.text = headline?.detail ?? '';
    _date = e?.startsAt ?? _lastEvening();
    _open = _opponent.text.isEmpty;
  }

  /// Passa a un'altra delle partite proposte: da sola non è una modifica.
  void _choose(ClubEvent? e) => setState(() {
    final untouched = _written() == _before;
    _fill(e);
    if (untouched) _before = _written();
    _error = null;
  });

  void _changeTeam(Team? t) {
    if (t == _team) return;
    _team = t;
    // I nomi si cercano da capo nella squadra nuova, come sul server.
    _goals.known.clear();
    _goalkeeperId = null;
  }

  @override
  void dispose() {
    for (final c in [_opponent, _competition, _for, _against, _notes]) {
      c.dispose();
    }
    _goals.dispose();
    super.dispose();
  }

  String? _text(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  /// Il torneo della partita: quello scelto, o quello della squadra scritto in "Torneo /
  /// giornata".
  Tournament? _tournament() {
    final all = ref.read(tournamentsProvider).value ?? const <Tournament>[];
    if (_tournamentChosen) {
      return all.where((t) => t.id == _tournamentId).firstOrNull;
    }
    return _kind == MatchKind.torneo
        ? tournamentIn(_competition.text, all.where((t) => t.team == _team))
        : null;
  }

  /// Il portiere della formazione pubblicata quella sera: vale per il primo risultato, come
  /// sul server.
  String? _publishedKeeper(Formation? f) {
    if (f == null || hasResult(widget.match) || !f.isPublishedOn(_date)) {
      return null;
    }
    return f.publishedPlayers?[0];
  }

  Future<bool> _ask(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Torna al modulo'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  /// Quello che non torna ma si può salvare lo stesso.
  String? _doubts(List<Member> players, int goalsFor) {
    final assigned = _goals.names.length;
    final unknown = _goals.unknown(players);
    final parts = [
      if (assigned > 0 && assigned != goalsFor)
        'I marcatori sono $assigned, i gol $goalsFor.',
      if (unknown.length == 1)
        '«${unknown.single}» non è in rosa: il suo gol non conta per nessuna carta.',
      if (unknown.length > 1)
        '${unknown.map((n) => '«$n»').join(', ')} non sono in rosa: i loro gol '
            'non contano per nessuna carta.',
    ];
    return parts.isEmpty ? null : parts.join('\n\n');
  }

  /// Un altro risultato della stessa partita: stesso evento, o stessa sera, squadra e
  /// avversario.
  ClubMatch? _duplicate(ClubMatch m) =>
      (ref.read(matchesProvider).value ?? const <ClubMatch>[])
          .where(
            (x) =>
                x.id != m.id &&
                hasResult(x) &&
                x.team == m.team &&
                (m.eventId != null && x.eventId == m.eventId ||
                    DateUtils.isSameDay(x.playedAt, m.playedAt) &&
                        sameName(x.opponent, m.opponent)),
          )
          .firstOrNull;

  Future<void> _save() async {
    final team = _team;
    final goalsFor = _goalsFor, goalsAgainst = _goalsAgainst;
    final timeline = _goals.timeline(goalsFor ?? 0, goalsAgainst ?? 0);
    final error = team == null
        ? 'Scegli la squadra che ha giocato.'
        : _opponent.text.trim().isEmpty
        ? "Inserisci il nome dell'avversario."
        : resultError(goalsFor, goalsAgainst) ??
              (timeline == null
                  ? 'Minuto non valido: scrivi un numero da 1 a '
                        '${MatchGoal.maxMinute}.'
                  : null);
    setState(() => _error = error);
    if (error != null) return;

    final players = teamPlayers(
      ref.read(rosaProvider).value ?? const [],
      team!,
    );
    if (_doubts(players, goalsFor ?? 0) case final doubts?) {
      if (!await _ask('Controlla i marcatori', doubts, 'Salva lo stesso')) {
        return;
      }
      if (!mounted) return;
      // Confermati: sono ospiti, la partita non li segnala più.
      for (final name in _goals.unknown(players)) {
        _goals.known[scorerKey(name)] = null;
      }
    }
    final keeper = _publishedKeeper(ref.read(formationProvider(team)).value);
    ClubMatch build(String id) => ClubMatch(
      id: id,
      kind: _kind,
      opponent: _opponent.text.trim(),
      playedAt: _date,
      competition: _kind == MatchKind.torneo ? _text(_competition) : null,
      home: _home,
      goalsFor: goalsFor,
      goalsAgainst: goalsAgainst,
      scorers: _goals.scorers,
      scorerIds: _goals.ids(players),
      notes: _text(_notes),
      team: team,
      eventId: _event?.id ?? widget.match?.eventId,
      tournamentId: _tournament()?.id,
      goalkeeperId: _goalkeeperId ?? keeper,
      timeline: timeline!,
    );
    final m = build(widget.match?.id ?? '');
    final first = hasResult(m) && !hasResult(widget.match);
    if (first && _duplicate(m) != null) {
      final ok = await _ask(
        "C'è già un risultato per questa partita",
        'Ne aggiungi un altro?',
        'Aggiungi',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    final repo = ref.read(matchesRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await repo.save(m);
      // Una vittoria si sente come un gol; il resto come una conferma.
      m.outcome == MatchOutcome.vittoria ? Haptics.goal() : Haptics.confirm();
      if (mounted) Navigator.of(context).pop(first ? build(id) : null);
      final late = m.timeline.isNotEmpty && repo.timelineMissing;
      if (late || !first) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              late
                  ? 'Partita salvata. I minuti dei gol si vedranno quando il '
                        'server del club sarà aggiornato.'
                  : 'Partita salvata.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyError(e, action: 'Salvataggio non riuscito');
        });
      }
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: calendarFirstDay,
      lastDate: calendarLastDay(italianDay(ref.read(clockProvider)())),
    );
    if (d == null) return;
    setState(
      () => _date = DateTime.utc(
        d.year,
        d.month,
        d.day,
        _date.hour,
        _date.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final note = TextStyle(fontSize: 14, color: p.textMuted);
    // Il torneo riconosciuto dal testo segue l'elenco, che può arrivare dopo.
    ref.watch(tournamentsProvider);
    final event = _event;
    final published = _publishedKeeper(switch (_team) {
      final team? => ref.watch(formationProvider(team)).value,
      null => null,
    });
    Widget goals(TextEditingController c, String label) => Expanded(
      child: TextField(
        controller: c,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(2),
        ],
        style: const TextStyle(
          fontFamily: sportFont,
          fontSize: 32,
          fontWeight: FontWeight.w700,
        ),
        decoration: InputDecoration(
          labelText: label,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 14,
          ),
        ),
      ),
    );
    return EditorSheet(
      title: event != null && !hasResult(widget.match)
          ? 'Risultato'
          : widget.match != null
          ? 'Modifica partita'
          : 'Nuova partita',
      changed: () => _written() != _before,
      saving: _saving,
      error: _error,
      fields: [
        if (_waiting.isNotEmpty) ...[
          const SectionLabel('Quale partita?'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final e in [..._waiting, null])
                ChoiceChip(
                  label: Text(
                    e == null
                        ? "Un'altra partita"
                        : '${eventVersus(e)} · '
                              '${DateFormat('EEE d', 'it').format(e.startsAt)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: event?.id == e?.id,
                  onSelected: (_) => _choose(e),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (_open || event != null && event.team == null) ...[
          SectionLabel(
            event != null && event.team == null
                ? 'Per quale squadra?'
                : 'Squadra',
          ),
          const SizedBox(height: 8),
          SegmentedButton<Team>(
            segments: [
              for (final t in Team.values)
                ButtonSegment(value: t, label: Text(t.short)),
            ],
            selected: {?_team},
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            onSelectionChanged: (s) {
              if (s.isEmpty) return;
              _changeTeam(s.first);
              _refresh();
            },
          ),
          const SizedBox(height: 12),
        ],
        if (_open) ..._matchFields(event) else _summary(p),
        const SizedBox(height: 16),
        Row(
          children: [
            goals(_for, _team?.short ?? 'Noi'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                ':',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
              ),
            ),
            goals(_against, 'Avversari'),
          ],
        ),
        if (event == null && !hasResult(widget.match)) ...[
          const SizedBox(height: 6),
          Text(
            'Lascia vuoto il punteggio se la partita non è ancora stata giocata.',
            style: note,
          ),
        ],
        GoalsField(
          goals: _goals,
          team: _team,
          day: _date,
          goalsFor: _goalsFor ?? 0,
          goalsAgainst: _goalsAgainst ?? 0,
          onChanged: _refresh,
        ),
        const SizedBox(height: 16),
        _GoalkeeperPicker(
          key: ValueKey(_team),
          team: _team,
          value: _goalkeeperId,
          published: published,
          onChanged: (id) => setState(() => _goalkeeperId = id),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Note / commento'),
        ),
      ],
      actions: [
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Salva partita'),
        ),
      ],
    );
  }

  /// La partita in due righe, quando si conosce già: chi, dove e quando.
  Widget _summary(AppPalette p) {
    final when = DateFormat('EEEE d MMMM yyyy', 'it').format(_date);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        children: [
          OpponentCrest(_opponent.text.trim(), size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _team == null
                      ? 'vs ${_opponent.text.trim()}'
                      : '${_team!.label} – ${_opponent.text.trim()}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                Text(
                  [
                    _kind == MatchKind.torneo
                        ? _text(_competition) ?? _kind.label
                        : _kind.label,
                    if (!_home) 'in trasferta',
                  ].join(' · '),
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
                Text(
                  '${when[0].toUpperCase()}${when.substring(1)}',
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _open = true),
            child: const Text('Cambia'),
          ),
        ],
      ),
    );
  }

  List<Widget> _matchFields(ClubEvent? event) => [
    SegmentedButton<MatchKind>(
      segments: const [
        ButtonSegment(value: MatchKind.torneo, label: Text('Torneo ufficiale')),
        ButtonSegment(value: MatchKind.amichevole, label: Text('Amichevole')),
      ],
      selected: {_kind},
      showSelectedIcon: false,
      onSelectionChanged: (s) => setState(() => _kind = s.first),
    ),
    const SizedBox(height: 12),
    if (_kind == MatchKind.torneo) ...[
      _TournamentPicker(
        team: _team,
        value: _tournament()?.id,
        onChanged: (t) => setState(() {
          _tournamentChosen = true;
          _tournamentId = t?.id;
          if (t != null && _competition.text.trim().isEmpty) {
            _competition.text = t.name;
          }
        }),
      ),
      TextField(
        controller: _competition,
        decoration: const InputDecoration(
          labelText: 'Torneo / giornata',
          hintText: 'es. FVPA Serie B – 3ª giornata',
        ),
        onChanged: (_) => _refresh(),
      ),
      const SizedBox(height: 12),
    ],
    TextField(
      controller: _opponent,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(
        labelText: 'Avversario',
        // Il titolo in calendario non lo dice: almeno si sa di che partita si parla.
        helperText: event == null ? null : 'In calendario: ${event.title}',
        helperMaxLines: 2,
      ),
      onChanged: (_) => _refresh(),
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Giocata in casa'),
      value: _home,
      onChanged: (v) => setState(() => _home = v),
    ),
    OutlinedButton.icon(
      onPressed: _pickDate,
      icon: const Icon(Icons.event_rounded),
      label: Text(DateFormat('EEEE d MMMM yyyy', 'it').format(_date)),
    ),
  ];
}

/// Portiere della partita: conta per la carta blu elettrico (tre partite di torneo senza
/// subire gol). Proposto solo se la formazione è stata pubblicata quella sera ([published]).
class _GoalkeeperPicker extends ConsumerWidget {
  const _GoalkeeperPicker({
    super.key,
    required this.team,
    required this.value,
    required this.published,
    required this.onChanged,
  });
  final Team? team;
  final String? value;
  final String? published;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = value ?? published;
    final members =
        (ref.watch(rosaProvider).value ?? const <Member>[])
            .where(
              (m) =>
                  m.id == chosen ||
                  m.active &&
                      m.role != ClubRole.pending &&
                      team != null &&
                      m.inTeam(team),
            )
            .toList()
          ..sort((a, b) {
            final pa = a.fieldPosition == 'POR' ? 0 : 1;
            final pb = b.fieldPosition == 'POR' ? 0 : 1;
            return pa != pb ? pa - pb : a.displayName.compareTo(b.displayName);
          });
    return DropdownButtonFormField<String?>(
      // La formazione può arrivare dopo il modulo.
      key: ValueKey((published, members.length)),
      initialValue: members.any((m) => m.id == chosen) ? chosen : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Portiere della partita',
        helperText: value == null && published != null
            ? 'Dalla formazione pubblicata quella sera'
            : null,
      ),
      items: [
        // Con la formazione di quella sera il server lo mette comunque: niente "Nessuno".
        if (published == null)
          const DropdownMenuItem(value: null, child: Text('Nessuno')),
        for (final m in members)
          DropdownMenuItem(
            value: m.id,
            child: Text(
              '${m.displayName}${m.fieldPosition == null ? '' : ' (${m.fieldPosition})'}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Scelta del torneo (tra quelli della squadra) a cui collegare la partita.
class _TournamentPicker extends ConsumerWidget {
  const _TournamentPicker({
    required this.team,
    required this.value,
    required this.onChanged,
  });
  final Team? team;
  final String? value;
  final ValueChanged<Tournament?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = (ref.watch(tournamentsProvider).value ?? const [])
        .where((t) => t.team == team || t.id == value)
        .toList();
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String?>(
        // Il torneo riconosciuto dal testo cambia mentre si scrive.
        key: ValueKey((team, value)),
        initialValue: value,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Torneo (facoltativo)'),
        items: [
          const DropdownMenuItem(value: null, child: Text('Nessuno')),
          for (final t in list)
            DropdownMenuItem(
              value: t.id,
              child: Text(t.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (id) => onChanged(list.where((t) => t.id == id).firstOrNull),
      ),
    );
  }
}
