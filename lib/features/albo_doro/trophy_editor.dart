import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../shared/editor_sheet.dart';
import '../lavagna/full_page.dart' show dangerButtonStyle;
import 'albo_doro_page.dart';
import 'trophy_shape_painter.dart';
import 'trophies_repository.dart';
import 'trophy.dart';

Future<void> showTrophyDetails(
  BuildContext context,
  Trophy t, {
  required bool canEdit,
}) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  builder: (context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(height: 140, width: 120, child: TrophyVisual(trophy: t)),
        const SizedBox(height: 12),
        Text(
          t.name,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(color: context.pal.accentText),
        ),
        Text(
          [
            if (t.competition != null) t.competition!,
            if (t.wonOn != null)
              DateFormat('d MMMM yyyy', 'it').format(t.wonOn!),
          ].join(' · '),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: context.pal.textSecondary),
        ),
        if (t.description != null && t.description!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            t.description!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, height: 1.4),
          ),
        ],
        if (canEdit) ...[
          const SizedBox(height: 20),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.center,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Elimina'),
                onPressed: () => _delete(context, t),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.edit_rounded),
                label: const Text('Modifica'),
                onPressed: () {
                  Navigator.of(context).pop();
                  showTrophyEditor(context, trophy: t);
                },
              ),
            ],
          ),
        ],
      ],
    ),
  ),
);

/// Toglie il trofeo dalla bacheca. Il foglio si chiude prima di chiederlo al server: se non
/// riesce, l'avviso si legge sulla pagina invece di restare lì sotto.
Future<void> _delete(BuildContext sheet, Trophy t) async {
  final ok = await showDialog<bool>(
    context: sheet,
    builder: (c) => AlertDialog(
      title: Text('Eliminare "${t.name}" dalla bacheca?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Annulla'),
        ),
        FilledButton(
          style: dangerButtonStyle(c),
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Elimina'),
        ),
      ],
    ),
  );
  if (ok != true || !sheet.mounted) return;
  final messenger = ScaffoldMessenger.of(sheet);
  final container = ProviderScope.containerOf(sheet, listen: false);
  Navigator.of(sheet).pop();
  try {
    await container.read(trophiesRepositoryProvider).delete(t);
    container.invalidate(trophiesProvider(t.seasonId));
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(friendlyError(e, action: 'Eliminazione non riuscita')),
      ),
    );
  }
}

/// Apre l'editor; restituisce l'id della stagione in cui è stato salvato il trofeo.
Future<String?> showTrophyEditor(
  BuildContext context, {
  Trophy? trophy,
  String? seasonLabel,
}) => showEditorSheet<String>(
  context,
  builder: (_) => _TrophyEditor(trophy: trophy, seasonLabel: seasonLabel),
);

class _TrophyEditor extends ConsumerStatefulWidget {
  const _TrophyEditor({this.trophy, this.seasonLabel});
  final Trophy? trophy;
  final String? seasonLabel;

  @override
  ConsumerState<_TrophyEditor> createState() => _TrophyEditorState();
}

class _TrophyEditorState extends ConsumerState<_TrophyEditor>
    with EditorSheetState {
  late final _name = TextEditingController(text: widget.trophy?.name);
  late final _competition = TextEditingController(
    text: widget.trophy?.competition,
  );
  late final _description = TextEditingController(
    text: widget.trophy?.description,
  );
  late final _season = TextEditingController(text: _startSeason());
  late TrophyShape _shape = widget.trophy?.shape ?? TrophyShape.coppa;
  late DateTime? _wonOn = widget.trophy?.wonOn ?? DateTime.now();
  Uint8List? _image;

  /// La stagione del trofeo da modificare; per uno nuovo quella aperta in bacheca.
  String _startSeason() {
    final id = widget.trophy?.seasonId;
    final seasons = ref.read(seasonsProvider).value ?? const [];
    return seasons.where((s) => s.id == id).firstOrNull?.label ??
        widget.seasonLabel ??
        currentSeasonLabel();
  }

  @override
  Object written() => (
    [
      _name,
      _competition,
      _description,
      _season,
    ].map((c) => c.text.trim()).join('\n'),
    _shape,
    _wonOn,
    _image,
  );

  @override
  void dispose() {
    for (final c in [_name, _competition, _description, _season]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _pickImage() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1000,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _image = bytes);
    } catch (e) {
      if (mounted) showError(friendlyError(e, action: 'Foto non caricata'));
    }
  }

  Future<void> _save() async {
    final name = _text(_name);
    final label = _season.text.trim();
    if (name == null) return showError('Scrivi il nome del trofeo.');
    if (!RegExp(r'^\d{4}/\d{2}$').hasMatch(label)) {
      return showError('La stagione si scrive così: 2025/26.');
    }
    await saveAndClose(() async {
      final repo = ref.read(trophiesRepositoryProvider);
      final season = await repo.ensureSeason(label);
      final t = widget.trophy;
      await repo.save(
        Trophy(
          id: t?.id ?? '',
          seasonId: season.id,
          name: name,
          competition: _text(_competition),
          wonOn: _wonOn,
          shape: _shape,
          imagePath: t?.imagePath,
          description: _text(_description),
        ),
        image: _image,
      );
      ref
        ..invalidate(seasonsProvider)
        ..invalidate(trophiesProvider(season.id));
      if (t != null && t.seasonId != season.id) {
        ref.invalidate(trophiesProvider(t.seasonId));
      }
      return season.id;
    }, failed: 'Salvataggio non riuscito');
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = _image != null || (widget.trophy?.hasImage ?? false);
    return EditorSheet(
      title: widget.trophy == null ? 'Nuovo trofeo' : 'Modifica trofeo',
      changed: changed,
      saving: saving,
      error: error,
      fields: [
        TextField(
          controller: _name,
          decoration: const InputDecoration(
            labelText: 'Nome del trofeo',
            hintText: 'es. Coppa FVPA',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _competition,
          decoration: const InputDecoration(
            labelText: 'Competizione (facoltativa)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _season,
          decoration: const InputDecoration(
            labelText: 'Stagione',
            hintText: '2025/26',
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_rounded),
          title: Text(
            _wonOn == null
                ? 'Data della vittoria'
                : DateFormat('d MMMM yyyy', 'it').format(_wonOn!),
          ),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: _wonOn ?? DateTime.now(),
              firstDate: DateTime(2020),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (d != null) setState(() => _wonOn = d);
          },
        ),
        const Text('Forma (usata se non carichi una foto)'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in TrophyShape.values)
              ChoiceChip(
                avatar: SizedBox(
                  width: 20,
                  height: 20,
                  child: CustomPaint(painter: TrophyShapePainter(s)),
                ),
                label: Text(s.label),
                selected: _shape == s,
                onSelected: (_) => setState(() => _shape = s),
              ),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: saving ? null : _pickImage,
          icon: Icon(
            hasImage
                ? Icons.check_circle_rounded
                : Icons.add_photo_alternate_rounded,
          ),
          label: Text(
            hasImage
                ? 'Foto del trofeo caricata (tocca per cambiarla)'
                : 'Carica foto del trofeo (PNG trasparente consigliato)',
          ),
        ),
        if (_image != null) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 120,
            child: Image.memory(_image!, fit: BoxFit.contain),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _description,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Descrizione (facoltativa)',
          ),
        ),
      ],
      actions: [
        FilledButton(
          onPressed: saving ? null : _save,
          child: const Text('Metti in bacheca'),
        ),
      ],
    );
  }
}
