import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/theme.dart';
import '../../shared/editor_sheet.dart';
import 'attendance.dart';

/// I motivi più comuni, da toccare invece di scrivere. Niente salute: li legge tutto il club.
const quickReasons = ['Lavoro', 'Studio', 'Cena', 'Famiglia'];

/// Le quattro ore proposte: ogni quarto d'ora dopo [from] (ora italiana), senza passare al
/// giorno dopo.
List<String> arrivalTimes(DateTime from) => [
  for (var i = 1; i <= 4; i++)
    if (from.add(Duration(minutes: 15 * i)) case final t when t.day == from.day)
      DateFormat('HH:mm').format(t),
];

/// Tutto quello che si può aggiungere a una risposta, in un foglio solo: l'ora di arrivo e il
/// motivo del ritardo, il motivo di un'assenza o, dopo le 18:30, che cosa è cambiato. Salva da
/// sé: mentre aspetta il pulsante gira, se non va l'errore resta qui con "Riprova".
class AnswerSheet extends StatefulWidget {
  const AnswerSheet({
    super.key,
    required this.title,
    required this.choices,
    required this.from,
    required this.save,
    this.intro,
    this.time,
    this.reason,
    this.action = 'Conferma',
  });

  final String title;
  final String? intro;

  /// Che cosa si può dire: una sola risposta, o due tra cui scegliere (dopo le 18:30).
  final List<AttendanceStatus> choices;

  /// L'ora dopo cui si può arrivare: di solito l'inizio della serata.
  final DateTime from;

  /// Ora ("22:10") e motivo già scelti.
  final String? time;
  final String? reason;
  final String action;

  /// Salva; un errore torna qui. [time] solo per il ritardo.
  final Future<void> Function(
    AttendanceStatus status,
    String? time,
    String? reason,
  )
  save;

  @override
  State<AnswerSheet> createState() => _AnswerSheetState();
}

class _AnswerSheetState extends State<AnswerSheet> {
  late AttendanceStatus _status = widget.choices.first;
  late final _reason = TextEditingController(text: widget.reason);
  late final _times = arrivalTimes(widget.from);

  /// Mezz'ora dopo l'inizio, se non c'è già un'ora: è il ritardo più comune.
  late String? _time =
      widget.time ?? _times.elementAtOrNull(1) ?? _times.lastOrNull;
  bool _saving = false;
  bool _failed = false;
  String? _error;

  bool get _late => _status == AttendanceStatus.ritardo;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _pick(VoidCallback change) {
    Haptics.tap();
    setState(() {
      change();
      _error = null;
    });
  }

  Future<void> _otherTime() async {
    // Mentre si salva l'orologio resterebbe aperto sopra il foglio che si chiude.
    if (_saving) return;
    final start = TimeOfDay.fromDateTime(widget.from);
    final now = _time?.split(':').map(int.parse).toList();
    final picked = await showTimePicker(
      context: context,
      helpText: 'A che ora arrivi?',
      initialTime: now == null
          ? start
          : TimeOfDay(hour: now[0], minute: now[1]),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    final from = DateFormat('HH:mm').format(widget.from);
    final time =
        '${'${picked.hour}'.padLeft(2, '0')}:${'${picked.minute}'.padLeft(2, '0')}';
    setState(() {
      // L'orologio accetta anche le 8 di mattina.
      if (time.compareTo(from) <= 0) {
        _error = 'Scegli un orario dopo le $from.';
      } else {
        _time = time;
        _error = null;
      }
    });
  }

  Future<void> _save() async {
    final reason = _reason.text.trim();
    if (_late && (_time == null || reason.isEmpty)) {
      setState(
        () => _error = _time == null
            ? 'Scegli a che ora arrivi.'
            : 'Scrivi il motivo del ritardo.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(
        _status,
        _late ? _time : null,
        reason.isEmpty ? null : reason,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failed = true;
        _error = friendlyError(e, action: 'Risposta non salvata');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget question(String text) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: p.text,
        ),
      ),
    );
    Widget pills(List<Widget> children) =>
        Wrap(spacing: 8, runSpacing: 8, children: children);
    final custom = _time != null && !_times.contains(_time);
    return EditorSheet(
      title: widget.title,
      saving: _saving,
      error: _error,
      // Un motivo scritto a mano non si perde per un tocco fuori.
      changed: () {
        final text = _reason.text.trim();
        return text != (widget.reason ?? '') && !quickReasons.contains(text);
      },
      fields: [
        if (widget.intro != null)
          Text(
            widget.intro!,
            style: TextStyle(fontSize: 15, color: p.textSecondary),
          ),
        if (widget.choices.length > 1) ...[
          const SizedBox(height: 12),
          pills([
            for (final s in widget.choices)
              _ChoicePill(
                label: s == AttendanceStatus.assente
                    ? 'Non vengo più'
                    : 'Arrivo più tardi',
                selected: s == _status,
                onTap: () => _pick(() => _status = s),
              ),
          ]),
        ],
        if (_late) ...[
          question('A che ora arrivi?'),
          pills([
            for (final t in _times)
              _ChoicePill(
                label: t,
                selected: t == _time,
                onTap: () => _pick(() => _time = t),
              ),
            _ChoicePill(
              label: custom ? _time! : 'Altro orario',
              semantics: custom ? 'Altro orario, $_time' : null,
              icon: Icons.schedule_rounded,
              selected: custom,
              onTap: _otherTime,
            ),
          ]),
        ],
        question(_late ? 'Perché?' : 'Perché? (facoltativo)'),
        ListenableBuilder(
          listenable: _reason,
          builder: (_, _) => pills([
            for (final r in quickReasons)
              _ChoicePill(
                label: r,
                selected: _reason.text.trim() == r,
                onTap: () => _pick(
                  () => _reason.text = _reason.text.trim() == r ? '' : r,
                ),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _reason,
          enabled: !_saving,
          maxLength: 200,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Motivo',
            hintText: 'es. Esco tardi dal lavoro',
            counterText: '',
          ),
        ),
      ],
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    semanticsLabel: 'Sto salvando',
                  ),
                )
              : Text(_failed && _error != null ? 'Riprova' : widget.action),
        ),
      ],
    );
  }
}

/// Una scelta a pillola, alta quanto un dito.
class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.semantics,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = selected ? p.accentText : p.text;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? p.accentTint : Colors.transparent,
          shape: StadiumBorder(
            side: BorderSide(
              color: selected ? p.chipBorder : p.borderStrong,
              width: 1.5,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: color),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        semanticsLabel: semantics,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
