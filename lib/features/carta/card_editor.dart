import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/providers.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/local_flags.dart';
import '../../core/theme.dart';
import '../../shared/editor_sheet.dart';
import '../../shared/ui.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import '../walkout/celebrations.dart';
import '../walkout/walkout_page.dart';
import 'card_colors.dart';
import 'card_stats.dart';
import 'carta_page.dart' show cardStatsProvider;
import 'fut_stats.dart';
import 'playstyle_ui.dart';

/// Il foglio per scrivere la propria carta (o quella di un compagno, per il Direttivo).
Future<void> showCardEditor(BuildContext context, Member member) =>
    showEditorSheet(context, builder: (_) => _CardEditor(member: member));

class _CardEditor extends ConsumerStatefulWidget {
  const _CardEditor({required this.member});
  final Member member;

  @override
  ConsumerState<_CardEditor> createState() => _CardEditorState();
}

class _CardEditorState extends ConsumerState<_CardEditor> {
  late int _overall = widget.member.overall ?? 70;
  late final _style = TextEditingController(text: widget.member.playStyle);
  late final _number = TextEditingController(
    text: widget.member.shirtNumber?.toString(),
  );
  late String? _position = widget.member.fieldPosition;
  late GamePlatform? _platform = widget.member.platform;
  late var _styles = [...widget.member.playStyles];
  late final _stats = {
    for (final s in FutStat.values)
      s: TextEditingController(text: widget.member.futStats[s]?.toString()),
  };
  late final String _before;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _before = _written();
    // L'archetipo scelto si accende anche scrivendolo a mano.
    _style.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _style.dispose();
    _number.dispose();
    for (final c in _stats.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Tutto quello che c'è nel foglio, per sapere se è cambiato qualcosa.
  String _written() => [
    _overall,
    _position,
    _number.text.trim(),
    _style.text.trim(),
    ..._styles,
    _platform,
    for (final c in _stats.values) c.text.trim(),
  ].join('|');

  /// Le statistiche scritte (vuote = non indicate; quelle dell'altro ruolo restano).
  FutStats get _futStats {
    var stats = FutStats.empty;
    for (final e in _stats.entries) {
      final v = int.tryParse(e.value.text.trim());
      if (v != null && v >= FutStats.min) stats = stats.withValue(e.key, v);
    }
    return stats;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final style = _style.text.trim();
    // Numero, stile e piattaforma lasciati vuoti si cancellano davvero.
    final updated = widget.member.copyWith(
      fieldPosition: _position,
      shirtNumber: int.tryParse(_number.text.trim()),
      overall: _overall,
      playStyle: style.isEmpty ? null : style,
      playStyles: _styles,
      platform: _platform,
      futStats: _futStats,
    );
    try {
      final rootContext = Navigator.of(context, rootNavigator: true).context;
      final messenger = ScaffoldMessenger.of(context);
      final before = widget.member.overall;
      final repo = ref.read(rosaRepositoryProvider);
      // L'overall lo decide il Direttivo: solo lui lo salva.
      if ((ref.read(profileProvider).value?.isDirettivo ?? false) &&
          _overall != before) {
        await repo.save(updated);
      } else {
        await repo.saveCard(updated);
      }
      Haptics.confirm();
      if (mounted) Navigator.of(context).pop();
      final missing = [
        if (_styles.isNotEmpty && repo.missingColumns.contains('play_styles'))
          'i PlayStyle',
        if (!updated.futStats.isEmpty &&
            repo.missingColumns.contains('fut_stats'))
          'le statistiche',
      ];
      if (missing.isNotEmpty) {
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(
              'Carta salvata, ma senza ${missing.join(' e ')}: il server del '
              'club non è ancora aggiornato. Inseriscili di nuovo più tardi.',
            ),
          ),
        );
      }
      // Overall salito: walkout subito (e segnato come visto su questo telefono).
      if (before != null && _overall > before && rootContext.mounted) {
        final me = ref.read(profileProvider).value;
        if (me?.id == updated.id) {
          await ref
              .read(localFlagsProvider)
              .setString(walkoutKey(updated.id), '$_overall');
        }
        final stats = ref.read(cardStatsProvider(updated.id));
        if (stats != null && rootContext.mounted) {
          await showWalkout(
            rootContext,
            member: updated,
            stats: stats,
            previousOverall: before,
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyError(e, action: 'Salvataggio non riuscito');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(profileProvider).value;
    final isDirettivo = me?.isDirettivo ?? false;
    final p = context.pal;
    return EditorSheet(
      title: 'La carta',
      changed: () => _written() != _before,
      saving: _saving,
      error: _error,
      fields: [
        if (isDirettivo)
          Row(
            children: [
              Text(
                '$_overall',
                style: TextStyle(
                  fontFamily: sportFont,
                  fontSize: 34,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
              const SizedBox(width: 8),
              // Il colore del livello, come il bordo della carta.
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: CardColors.tier(tierOf(_overall)),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'OVERALL',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.3,
                  color: p.textMuted,
                ),
              ),
              Expanded(
                child: Slider(
                  value: _overall.toDouble(),
                  min: overallMin.toDouble(),
                  max: overallMax.toDouble(),
                  divisions: overallMax - overallMin,
                  label: '$_overall',
                  onChanged: (v) => setState(() => _overall = v.round()),
                ),
              ),
            ],
          )
        else
          Text(
            'L\'overall lo assegna il Direttivo.',
            style: TextStyle(fontSize: 14, color: p.textMuted),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _position,
                decoration: const InputDecoration(labelText: 'Ruolo'),
                items: [
                  for (final p in fieldPositions)
                    DropdownMenuItem(value: p, child: Text(p)),
                ],
                onChanged: (v) => setState(() => _position = v),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              // Con il testo grande un po' di più, per leggere "Numero" intero.
              width: MediaQuery.textScalerOf(context)
                  .scale(100)
                  .clamp(100, 130),
              child: TextField(
                controller: _number,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                decoration: const InputDecoration(labelText: 'Numero'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        _StatsEditor(
          position: _position,
          mine: me?.id == widget.member.id,
          start: isDirettivo ? _overall : widget.member.overall ?? 70,
          controllers: _stats,
        ),
        const SizedBox(height: 20),
        const SectionLabel('Archetipo', gold: true),
        const SizedBox(height: 4),
        ArchetypePicker(
          selected: _style.text,
          onChanged: (name) => _style.text = name ?? '',
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _style,
          maxLength: 24,
          decoration: const InputDecoration(
            labelText: 'Stile di gioco',
            hintText: 'Un archetipo qui sopra, o scrivi il tuo',
          ),
        ),
        PlayStylePicker(
          codes: _styles,
          onChanged: (codes) => setState(() => _styles = codes),
        ),
        const SizedBox(height: 16),
        const SectionLabel('Piattaforma', gold: true),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final p in GamePlatform.values)
              ChoiceChip(
                label: Text(p.label),
                selected: _platform == p,
                onSelected: (on) => setState(() => _platform = on ? p : null),
              ),
          ],
        ),
      ],
      actions: [
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Salva la carta'),
        ),
      ],
    );
  }
}

/// Le sei statistiche da copiare dal gioco (quelle da portiere per il POR): si scrivono, o
/// si aggiustano con − e +.
class _StatsEditor extends StatelessWidget {
  const _StatsEditor({
    required this.position,
    required this.mine,
    required this.start,
    required this.controllers,
  });
  final String? position;

  /// È la propria carta.
  final bool mine;

  /// Da dove parte una casella vuota al primo tocco su − o +: l'overall.
  final int start;
  final Map<FutStat, TextEditingController> controllers;

  void _step(FutStat stat, int by) {
    final field = controllers[stat]!;
    final now = int.tryParse(field.text.trim());
    final next = now == null
        ? start
        : (now + by).clamp(FutStats.min, FutStats.max);
    field.text = '$next';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(
          position == 'POR' ? 'Statistiche da portiere' : 'Statistiche',
          gold: true,
        ),
        const SizedBox(height: 4),
        Text(
          'Copia i numeri dal ${mine ? 'tuo' : 'suo'} Pro in FC, da 1 a 99. '
          'Quelli lasciati vuoti sulla carta sono un trattino.',
          style: TextStyle(fontSize: 14, color: p.textMuted),
        ),
        const SizedBox(height: 8),
        for (final s in FutStat.forPosition(position)) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: ExcludeSemantics(
                  // Una parola sola: si stringe invece di spezzarsi.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(s.label, style: const TextStyle(fontSize: 16)),
                  ),
                ),
              ),
              IconButton(
                tooltip: '${s.label}, uno in meno',
                icon: const Icon(Icons.remove_rounded),
                onPressed: () => _step(s, -1),
              ),
              SizedBox(
                width: 64,
                child: MergeSemantics(
                  child: Semantics(
                    label: s.label,
                    child: TextField(
                      key: ValueKey('statistica-${s.key}'),
                      controller: controllers[s],
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      textAlign: TextAlign.center,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      style: const TextStyle(
                        fontFamily: sportFont,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: const InputDecoration(
                        hintText: '–',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: '${s.label}, uno in più',
                icon: const Icon(Icons.add_rounded),
                onPressed: () => _step(s, 1),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
