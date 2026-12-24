import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/ui.dart';
import '../carta/card_stats.dart';
import '../formazione/formation_repository.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'match.dart';
import 'result_ui.dart' show shortName;

/// Un gol nostro nel modulo: chi l'ha segnato (null = non si sa ancora) e il minuto.
class _Goal {
  _Goal([int? minute])
    : minute = TextEditingController(text: minute?.toString());
  String? scorer;
  final TextEditingController minute;
}

/// I gol di una partita mentre se ne scrive il risultato: una riga per gol, con il
/// marcatore e il minuto insieme, così togliere o cambiare un nome non sposta i minuti
/// degli altri.
class MatchGoals {
  MatchGoals(this._match) {
    final m = _match;
    if (m == null) return;
    known.addAll(m.scorerIds ?? const {});
    final names = scorerPerGoal(m.scorers);
    final rows = names.length > (m.goalsFor ?? 0)
        ? names.length
        : m.goalsFor ?? 0;
    for (var i = 0; i < rows; i++) {
      _ours.add(_Goal()..scorer = i < names.length ? names[i] : null);
    }
    // Ogni minuto salvato torna sulla riga del suo marcatore, i rimasti in ordine.
    final left = [
      for (final g in m.timeline)
        if (g.ours) g,
    ];
    for (final byName in [true, false]) {
      for (final row in _ours) {
        if (row.minute.text.isNotEmpty) continue;
        final goal = left
            .where(
              (g) =>
                  !byName ||
                  (row.scorer != null &&
                      g.scorer?.toLowerCase() == row.scorer!.toLowerCase()),
            )
            .firstOrNull;
        if (goal == null) continue;
        row.minute.text = '${goal.minute}';
        left.remove(goal);
      }
    }
    _theirs.addAll([
      for (final g in m.timeline)
        if (!g.ours) TextEditingController(text: '${g.minute}'),
    ]);
  }

  final ClubMatch? _match;
  final _ours = <_Goal>[];
  final _theirs = <TextEditingController>[];
  final _removed = <_Goal>[];

  /// Di chi sono i nomi già riconosciuti o scelti con un tocco (vedi
  /// [ClubMatch.scorerIds]).
  final known = <String, String?>{};

  void dispose() {
    for (final c in [
      for (final g in [..._ours, ..._removed]) g.minute,
      ..._theirs,
    ]) {
      c.dispose();
    }
  }

  /// Le righe dei nostri gol: tante quante il risultato, o di più se i nomi scritti sono di
  /// più. Se il punteggio scende se ne vanno prima quelle senza nome. Non si accorciano mai
  /// davvero: un punteggio corretto per sbaglio non fa perdere quello che c'era.
  List<_Goal> _rows(int goalsFor) {
    while (_ours.length < goalsFor) {
      _ours.add(_Goal());
    }
    final named = _ours.lastIndexWhere((g) => g.scorer != null) + 1;
    final rows = _ours.sublist(0, named > goalsFor ? named : goalsFor);
    var extra = rows.length - goalsFor;
    return [
      for (final g in rows)
        if (g.scorer != null || extra-- <= 0) g,
    ];
  }

  List<TextEditingController> _against(int goalsAgainst) {
    while (_theirs.length < goalsAgainst) {
      _theirs.add(TextEditingController());
    }
    return _theirs.sublist(0, goalsAgainst);
  }

  /// Un nome per ogni gol assegnato.
  List<String> get names => [for (final g in _ours) ?g.scorer];

  /// I marcatori da salvare. Se i nomi non sono cambiati, com'erano scritti.
  String? get scorers {
    final before = scorerPerGoal(_match?.scorers).toList()..sort();
    final now = names..sort();
    return before.join('\n') == now.join('\n')
        ? _match?.scorers
        : writeScorers(names);
  }

  /// Di chi è ogni nome, cercando quelli nuovi tra [players]: è quello che si salva.
  Map<String, String?> ids(Iterable<Member> players) =>
      resolveScorers(writeScorers(names), players, known: known);

  /// I nomi che non sono di nessuno: il loro gol non conta per la carta di nessuno.
  Set<String> unknown(Iterable<Member> players) {
    final ids = this.ids(players);
    return {
      for (final name in names)
        if (!isOwnGoal(name) && !ids.containsKey(scorerKey(name))) name,
    };
  }

  /// Assegna a [name] il primo gol senza marcatore.
  void _assign(String name, int goalsFor) =>
      _rows(goalsFor).where((g) => g.scorer == null).firstOrNull?.scorer = name;

  void _assignTo(Member m, Iterable<Member> players, int goalsFor) {
    final ids = this.ids(players);
    // Se è già scritto in un altro modo ("Rossi") si continua con quello.
    final name =
        names.where((n) => ids[scorerKey(n)] == m.id).firstOrNull ??
        scorerName(m, players);
    known[scorerKey(name)] = m.id;
    _assign(name, goalsFor);
  }

  /// Toglie il nome dalla riga [g]; se le righe sono più dei gol se ne va tutta la riga.
  void _clear(_Goal g, int goalsFor) {
    final rows = _rows(goalsFor);
    if (rows.length > goalsFor) {
      _ours.remove(g);
      _removed.add(g);
    } else {
      // Le righe nascoste vanno in fondo: senza nome, questa cederebbe il posto a loro.
      final hidden = [..._ours.where((x) => !rows.contains(x))];
      _ours
        ..clear()
        ..addAll([...rows, ...hidden]);
      g.scorer = null;
    }
  }

  /// Quello che c'è scritto, per accorgersi di una modifica.
  String written(int goalsFor, int goalsAgainst) => [
    for (final g in _rows(goalsFor)) '${g.scorer ?? ''}@${g.minute.text}',
    for (final c in _against(goalsAgainst)) c.text,
  ].join('\n');

  /// Minuto scritto in un campo: null se vuoto, -1 se fuori misura.
  static int? _minuteIn(TextEditingController c) {
    final text = c.text.trim();
    if (text.isEmpty) return null;
    final m = int.tryParse(text);
    return m == null || m < 1 || m > MatchGoal.maxMinute ? -1 : m;
  }

  /// I gol con il minuto da salvare (null = un minuto non valido).
  List<MatchGoal>? timeline(int goalsFor, int goalsAgainst) {
    final goals = <MatchGoal>[];
    for (final g in _rows(goalsFor).take(goalsFor)) {
      final minute = _minuteIn(g.minute);
      if (minute == -1) return null;
      if (minute == null) continue;
      goals.add(
        MatchGoal(
          minute: minute,
          ours: true,
          scorer: g.scorer?.characters.take(60).toString(),
        ),
      );
    }
    for (final c in _against(goalsAgainst)) {
      final minute = _minuteIn(c);
      if (minute == -1) return null;
      if (minute != null) goals.add(MatchGoal(minute: minute, ours: false));
    }
    return sortedGoals(goals);
  }
}

/// Chi ha segnato (un tocco sul nome per ogni gol) e a che minuto. I nomi sono quelli della
/// squadra che gioca, prima gli undici della formazione di quella sera.
class GoalsField extends ConsumerStatefulWidget {
  const GoalsField({
    super.key,
    required this.goals,
    required this.team,
    required this.day,
    required this.goalsFor,
    required this.goalsAgainst,
    required this.onChanged,
  });
  final MatchGoals goals;
  final Team? team;
  final DateTime day;
  final int goalsFor;
  final int goalsAgainst;
  final VoidCallback onChanged;

  @override
  ConsumerState<GoalsField> createState() => _GoalsFieldState();
}

class _GoalsFieldState extends ConsumerState<GoalsField> {
  /// Oltre questi, i nomi stanno dietro "Altri".
  static const _few = 12;
  bool _all = false;

  void _change(VoidCallback change) {
    change();
    widget.onChanged();
  }

  Future<void> _otherName(List<Member> roster, List<Member> players) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(),
    );
    if (name == null || !mounted) return;
    // Scritto a mano può essere comunque uno del club, anche dell'altra squadra.
    final member =
        findScorer(name, players) ??
        findScorer(name, roster.where((m) => m.active));
    _change(
      () => member == null
          ? widget.goals._assign(name, widget.goalsFor)
          : widget.goals._assignTo(member, players, widget.goalsFor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final goals = widget.goals;
    final goalsFor = widget.goalsFor;
    final rows = goals._rows(goalsFor);
    final against = goals._against(widget.goalsAgainst);
    final team = widget.team;
    if (rows.isEmpty && against.isEmpty) return const SizedBox.shrink();
    final roster = ref.watch(rosaProvider).value ?? const <Member>[];
    final members = {for (final m in roster) m.id: m};
    final players = team == null ? const <Member>[] : teamPlayers(roster, team);
    final ids = goals.ids(players);
    final assigned = goals.names.length;
    final free = assigned < goalsFor;
    final scored = <String, int>{};
    for (final n in goals.names) {
      if (ids[scorerKey(n)] case final id?) {
        scored.update(id, (g) => g + 1, ifAbsent: () => 1);
      }
    }
    final formation = team == null
        ? null
        : ref.watch(formationProvider(team)).value;
    final choices = scorerChoices(
      players,
      formation != null && formation.isPublishedOn(widget.day)
          ? formation.publishedPlayers ?? const {}
          : const {},
    );
    final shown = _all || choices.length <= _few + 2 ? choices.length : _few;
    Widget chip(String label, VoidCallback? onTap, {bool on = false}) =>
        ActionChip(
          label: Text(label),
          backgroundColor: on ? p.accentTint : null,
          onPressed: onTap,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionLabel(
            'Marcatori',
            trailing: Text(
              assigned > goalsFor
                  ? '$assigned nomi per $goalsFor gol'
                  : '$assigned di $goalsFor gol assegnati',
              style: TextStyle(
                fontSize: 14,
                color: assigned > goalsFor ? p.warning : p.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 4),
          if (free)
            Wrap(
              spacing: 8,
              children: [
                for (final m in choices.take(shown))
                  chip(
                    _shortLabel(m, players, scored[m.id] ?? 0),
                    () => _change(() => goals._assignTo(m, players, goalsFor)),
                    on: scored.containsKey(m.id),
                  ),
                if (shown < choices.length)
                  chip(
                    'Altri ${choices.length - shown}',
                    () => setState(() => _all = true),
                  ),
                chip(
                  'Autogol',
                  () => _change(() => goals._assign('Autogol', goalsFor)),
                ),
                chip('Altro nome', () => _otherName(roster, players)),
              ],
            )
          else
            Text(
              'Per cambiare un nome, toglilo con la X.',
              style: TextStyle(fontSize: 14, color: p.textMuted),
            ),
        ],
        const SizedBox(height: 14),
        Text('Minuti dei gol', style: Theme.of(context).textTheme.titleSmall),
        Text(
          'Facoltativi: servono per il tabellone e la cronaca della partita.',
          style: TextStyle(fontSize: 14, color: p.textMuted),
        ),
        for (final (i, g) in rows.indexed)
          _GoalRow(
            key: ObjectKey(g),
            fieldKey: Key('minuto-noi-$i'),
            minute: g.minute,
            ours: true,
            name: switch (ids[scorerKey(g.scorer ?? '')]) {
              final id? => members[id]?.displayName ?? g.scorer,
              null => g.scorer,
            },
            unknown:
                g.scorer != null &&
                !isOwnGoal(g.scorer!) &&
                !ids.containsKey(scorerKey(g.scorer!)),
            onClear: g.scorer == null
                ? null
                : () => _change(() => goals._clear(g, goalsFor)),
          ),
        for (final (i, c) in against.indexed)
          _GoalRow(
            key: ObjectKey(c),
            fieldKey: Key('minuto-loro-$i'),
            minute: c,
            ours: false,
            name: against.length == 1 ? 'Gol subito' : 'Gol subito ${i + 1}',
          ),
      ],
    );
  }
}

/// I pulsanti dei marcatori: prima gli undici di quella sera ([eleven]: casella →
/// giocatore), dall'attacco alla porta, poi gli altri; in fondo chi non ha un ruolo.
List<Member> scorerChoices(List<Member> players, Map<int, String> eleven) {
  final slot = {for (final e in eleven.entries) e.value: e.key};
  int rank(Member m) => switch (slot[m.id]) {
    final s? => 99 - s,
    // L'elenco dei ruoli va dalla porta all'attacco.
    null => 200 - fieldPositions.indexOf(m.fieldPosition ?? ''),
  };
  return [...players]..sort((a, b) {
    final byRank = rank(a).compareTo(rank(b));
    return byRank != 0 ? byRank : a.displayName.compareTo(b.displayName);
  });
}

/// "Rossi", "Rossi ×2" se ha già segnato; con un omonimo il nome che lo distingue.
String _shortLabel(Member m, List<Member> players, int goals) {
  final short = shortName(m.displayName);
  final alone = players.where((x) => shortName(x.displayName) == short);
  final name = alone.length == 1 ? short : scorerName(m, players);
  return goals == 0 ? name : '$name ×$goals';
}

/// Un gol: chi l'ha segnato, il minuto e, per i nostri, la X che toglie il nome.
class _GoalRow extends StatelessWidget {
  const _GoalRow({
    super.key,
    required this.fieldKey,
    required this.minute,
    required this.ours,
    this.name,
    this.unknown = false,
    this.onClear,
  });
  final Key fieldKey;
  final TextEditingController minute;
  final bool ours;

  /// null = non si sa ancora chi ha segnato.
  final String? name;

  /// Il nome non è di nessuno in rosa.
  final bool unknown;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final clear = onClear;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(
            Icons.sports_soccer_rounded,
            size: 20,
            color: ours ? p.accentText : p.textMuted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name ?? 'Chi ha segnato?',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    color: name == null ? p.textMuted : p.text,
                  ),
                ),
                if (unknown)
                  Text(
                    'Non è in rosa',
                    style: TextStyle(fontSize: 13, color: p.warning),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 84,
            child: Semantics(
              label: 'Minuto, ${name ?? 'gol senza marcatore'}',
              child: TextField(
                key: fieldKey,
                controller: minute,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(3),
                ],
                decoration: const InputDecoration(
                  hintText: 'min',
                  suffixText: "'",
                  isDense: true,
                ),
              ),
            ),
          ),
          // Lo spazio resta anche senza X: i minuti stanno in colonna.
          SizedBox(
            width: 48,
            child: clear == null
                ? null
                : IconButton(
                    tooltip: 'Togli $name',
                    onPressed: clear,
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Un marcatore scritto a mano (un ospite, chi non è ancora in rosa).
class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    // Virgole e a capo separano i marcatori: dentro un nome non ci stanno.
    final name = _name.text.replaceAll(RegExp(r'[,;\s]+'), ' ').trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Chi ha segnato?'),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(
        labelText: 'Nome',
        helperText: 'Se non è in rosa, il gol non conta per nessuna carta.',
        helperMaxLines: 2,
        counterText: '',
      ),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(onPressed: _done, child: const Text('Aggiungi')),
    ],
  );
}
