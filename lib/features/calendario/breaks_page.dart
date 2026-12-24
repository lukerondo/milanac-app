import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart' show ContentWidth;
import '../../shared/ui.dart';
import '../presenze/evening.dart';
import 'club_break.dart';
import 'club_event.dart';
import 'events_repository.dart';

/// Pause del club: il Direttivo ferma le serate per una festa o per qualche giorno. Le
/// feste vicine sono già pronte da confermare.
class BreaksPage extends ConsumerWidget {
  const BreaksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = italianDay(ref.watch(clockProvider)());
    final all = ref.watch(clubBreaksProvider) ?? const <ClubBreak>[];
    final events = ref.watch(eventsProvider).value ?? const <ClubEvent>[];
    final current = [
      for (final b in all)
        if (!b.endsOn.isBefore(today)) b,
    ];
    final holidays = holidaysToDecide(
      today: today,
      breaks: all,
      events: events,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('PAUSE DEL CLUB'),
        flexibleSpace: const Align(
          alignment: Alignment.topCenter,
          child: GoldRule(),
        ),
      ),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Text(
              'Durante una pausa niente allenamento e nessuno risulta assente. '
              'Una partita messa in calendario si gioca lo stesso.\n'
              'I promemoria sui telefoni si aggiornano quando si apre l\'app: se '
              'metti o togli una pausa all\'ultimo momento, avvisa anche tu.',
              style: TextStyle(fontSize: 15, color: p.textSecondary),
            ),
            if (holidays.isNotEmpty) ...[
              const SizedBox(height: 20),
              const SectionLabel('Feste in arrivo', gold: true),
              const SizedBox(height: 8),
              for (final h in holidays) ...[
                _HolidayCard(key: ValueKey((h.name, h.from)), holiday: h),
                const SizedBox(height: 10),
              ],
            ],
            const SizedBox(height: 20),
            const SectionLabel('Pause decise'),
            const SizedBox(height: 8),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (current.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Nessuna pausa: si gioca dal lunedì al venerdì, '
                        '$eveningHours.',
                        style: TextStyle(fontSize: 15, color: p.textMuted),
                      ),
                    ),
                  for (final (i, b) in current.indexed) ...[
                    if (i > 0) Divider(indent: 66, color: p.divider),
                    BreakRow(
                      pause: b,
                      onTap: () => showBreakEditor(context, pause: b),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => showBreakEditor(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nuova pausa'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Una festa su cui decidere: un tocco e una conferma, e la pausa è fatta.
class _HolidayCard extends ConsumerStatefulWidget {
  const _HolidayCard({super.key, required this.holiday});
  final HolidayStop holiday;

  @override
  ConsumerState<_HolidayCard> createState() => _HolidayCardState();
}

class _HolidayCardState extends ConsumerState<_HolidayCard> {
  bool _saving = false;

  /// Lo legge tutto il club, e un secondo tocco nello stesso punto prenderebbe la festa dopo:
  /// si chiede conferma.
  Future<bool> _confirm() async {
    final h = widget.holiday;
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${h.name}: niente serate?'),
        content: Text(
          '${_capitalized(breakDays(h.from, h.to))}, per tutto il club. '
          'I ragazzi lo leggono in Comunicazioni.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Conferma'),
          ),
        ],
      ),
    );
    return sure ?? false;
  }

  Future<void> _stop() async {
    final h = widget.holiday;
    final messenger = ScaffoldMessenger.of(context);
    if (!await _confirm() || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(breaksRepositoryProvider)
          .save(ClubBreak(startsOn: h.from, endsOn: h.to, reason: h.name));
      Haptics.confirm();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${h.name}: serate in pausa. Il club lo legge in Comunicazioni.',
          ),
        ),
      );
      // La card sparisce da sola quando la pausa arriva nell'elenco: fino ad allora i pulsanti
      // restano spenti.
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(friendlyError(e, action: 'Pausa non salvata'))),
      );
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final h = widget.holiday;
    return AppCard(
      important: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            h.name.toUpperCase(),
            style: TextStyle(
              fontFamily: sportFont,
              fontWeight: FontWeight.w600,
              fontSize: 22,
              letterSpacing: .4,
              color: p.text,
            ),
          ),
          Text(
            _capitalized(breakDays(h.from, h.to)),
            style: TextStyle(fontSize: 15, color: p.textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _saving ? null : _stop,
                  child: const Text('Metti in pausa'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => showBreakEditor(
                          context,
                          initial: ClubBreak(
                            startsOn: h.from,
                            endsOn: h.to,
                            reason: h.name,
                          ),
                        ),
                  child: const Text('Cambia giorni'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _capitalized(String s) => '${s[0].toUpperCase()}${s.substring(1)}';

/// Una pausa: icona, motivo, giorni e per chi vale.
class BreakRow extends StatelessWidget {
  const BreakRow({super.key, required this.pause, this.onTap});
  final ClubBreak pause;

  /// null = sola lettura (chi non è del Direttivo).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final b = pause;
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.pause_circle_rounded, size: 34, color: p.accentText),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      b.reason.isEmpty ? 'Pausa' : 'Pausa · ${b.reason}',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        _capitalized(breakDays(b.startsOn, b.endsOn)),
                        if (b.team != null) 'solo ${teamTabLabel(b.team!)}',
                      ].join(' · '),
                      style: TextStyle(fontSize: 14, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(Icons.chevron_right_rounded, size: 22, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Nuova pausa ([initial] = giorni e motivo già proposti) o modifica di [pause].
Future<void> showBreakEditor(
  BuildContext context, {
  ClubBreak? pause,
  ClubBreak? initial,
}) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _BreakEditor(pause: pause, initial: initial),
);

class _BreakEditor extends ConsumerStatefulWidget {
  const _BreakEditor({this.pause, this.initial});
  final ClubBreak? pause;
  final ClubBreak? initial;

  @override
  ConsumerState<_BreakEditor> createState() => _BreakEditorState();
}

class _BreakEditorState extends ConsumerState<_BreakEditor> {
  late final DateTime _today = italianDay(ref.read(clockProvider)());
  late final ClubBreak? _start = widget.pause ?? widget.initial;
  late DateTimeRange _days = DateTimeRange(
    start: _start?.startsOn ?? _today,
    end: _start?.endsOn ?? _today,
  );
  late Team? _team = _start?.team;
  late final _reason = TextEditingController(text: _start?.reason);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pickDays() async {
    // Come sul server: al massimo due settimane fa e meno di cento giorni di fila.
    final first = DateTime(_today.year, _today.month, _today.day - 14);
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _days,
      firstDate: _days.start.isBefore(first) ? _days.start : first,
      lastDate: DateTime(_today.year + 1, _today.month, _today.day),
      helpText: 'Primo e ultimo giorno di pausa',
      saveText: 'Fatto',
    );
    if (picked == null) return;
    setState(() {
      _days = DateTimeRange(
        start: DateUtils.dateOnly(picked.start),
        end: DateUtils.dateOnly(picked.end),
      );
      _error = null;
    });
  }

  Future<void> _run(Future<void> Function() action, String failed) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      Haptics.confirm();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyError(e, action: failed);
        });
      }
    }
  }

  Future<void> _save() async {
    if (_days.end.difference(_days.start).inDays >= 99) {
      setState(() => _error = 'Una pausa dura al massimo cento giorni.');
      return;
    }
    await _run(
      () => ref
          .read(breaksRepositoryProvider)
          .save(
            ClubBreak(
              id: widget.pause?.id ?? '',
              startsOn: _days.start,
              endsOn: _days.end,
              team: _team,
              reason: _reason.text.trim(),
            ),
          ),
      'Pausa non salvata',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final events = ref.watch(eventsProvider).value ?? const <ClubEvent>[];
    // Le partite di quei giorni restano: il Direttivo lo deve sapere prima di salvare.
    final kept = events.where((e) {
      final day = DateUtils.dateOnly(e.startsAt);
      return e.type != EventType.riunione &&
          !day.isBefore(_days.start) &&
          !day.isAfter(_days.end) &&
          (_team == null || e.team == null || e.team == _team);
    }).toList();
    final note = TextStyle(fontSize: 14, color: p.textSecondary);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.pause == null ? 'NUOVA PAUSA' : 'MODIFICA PAUSA',
              style: TextStyle(
                fontFamily: sportFont,
                fontWeight: FontWeight.w600,
                fontSize: 22,
                letterSpacing: .5,
                color: p.text,
              ),
            ),
            const SizedBox(height: 16),
            const SectionLabel('Giorni'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _pickDays,
              icon: const Icon(Icons.date_range_rounded),
              label: Text(_capitalized(breakDays(_days.start, _days.end))),
            ),
            const SizedBox(height: 16),
            const SectionLabel('Per chi'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterPill(
                  label: 'Tutto il club',
                  selected: _team == null,
                  onTap: () => setState(() => _team = null),
                ),
                for (final t in Team.values)
                  FilterPill(
                    label: teamTabLabel(t),
                    selected: _team == t,
                    onTap: () => setState(() => _team = t),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _reason,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Motivo (facoltativo)',
                hintText: 'es. Natale',
                counterText: '',
              ),
            ),
            if (_team != null) ...[
              const SizedBox(height: 10),
              Text(
                'Chi gioca anche nell\'altra squadra ha comunque la serata.',
                style: note,
              ),
            ],
            if (kept.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                kept.length == 1
                    ? 'Resta in calendario: ${kept.single.title}, '
                          '${DateFormat('EEE d MMMM', 'it').format(kept.single.startsAt)}.'
                    : 'Restano in calendario ${kept.length} eventi di quei giorni.',
                style: note,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 15, color: p.danger),
                ),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(widget.pause == null ? 'Metti in pausa' : 'Salva'),
            ),
            if (widget.pause != null) ...[
              const SizedBox(height: 6),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: p.danger),
                onPressed: _saving
                    ? null
                    : () => _run(
                        () => ref
                            .read(breaksRepositoryProvider)
                            .delete(widget.pause!.id),
                        'Pausa non tolta',
                      ),
                child: const Text('Togli la pausa: si gioca'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
