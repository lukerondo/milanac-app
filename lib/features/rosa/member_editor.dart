import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/errors.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/big_text.dart';
import '../../shared/editor_sheet.dart';
import '../lavagna/full_page.dart' show dangerButtonStyle;
import 'member.dart';
import 'rosa_repository.dart';

Future<void> showMemberEditor(BuildContext context, Member member) =>
    showEditorSheet(context, builder: (_) => _MemberEditor(member: member));

/// Scheda di modifica di un membro (solo Direttivo).
class _MemberEditor extends ConsumerStatefulWidget {
  const _MemberEditor({required this.member});
  final Member member;

  @override
  ConsumerState<_MemberEditor> createState() => _MemberEditorState();
}

class _MemberEditorState extends ConsumerState<_MemberEditor>
    with EditorSheetState {
  late final _name = TextEditingController(text: widget.member.displayName);
  late final _gamertag = TextEditingController(text: widget.member.gamertag);
  late final _number = TextEditingController(
    text: widget.member.shirtNumber?.toString(),
  );
  late ClubRole _role = widget.member.role;
  late String? _position = widget.member.fieldPosition;
  late DateTime _joinedAt = widget.member.joinedAt;
  late Set<Team> _teams = widget.member.teams;

  /// Ruoli nel Direttivo (Capitano, Resp. Presenze...): almeno uno per il Direttivo.
  late final Set<DirettivoRole> _labels = widget.member.direttivoRoles.toSet();

  bool get _wasDirettivo => widget.member.role == ClubRole.direttivo;

  @override
  Object written() => (
    [_name, _gamertag, _number].map((c) => c.text.trim()).join('\n'),
    _role,
    _position,
    _joinedAt,
    Team.values.where(_teams.contains).join(),
    DirettivoRole.values.where(_labels.contains).join(),
  );

  @override
  void dispose() {
    _name.dispose();
    _gamertag.dispose();
    _number.dispose();
    super.dispose();
  }

  Future<void> _save({bool active = true}) async {
    if (_role == ClubRole.direttivo && _labels.isEmpty) {
      return showError('Scegli almeno un ruolo nel Direttivo.');
    }
    final gamertag = _gamertag.text.trim();
    // Gamertag e numero lasciati vuoti si cancellano davvero.
    final updated = widget.member.copyWith(
      displayName: _name.text.trim().isEmpty
          ? widget.member.displayName
          : _name.text.trim(),
      gamertag: gamertag.isEmpty ? null : gamertag,
      role: _role,
      fieldPosition: _position,
      shirtNumber: int.tryParse(_number.text.trim()),
      joinedAt: _joinedAt,
      active: active,
      teams: _teams,
      direttivoRoles: [
        if (_role == ClubRole.direttivo)
          for (final r in DirettivoRole.values)
            if (_labels.contains(r)) r,
      ],
    );
    await saveAndClose(
      () => ref.read(rosaRepositoryProvider).save(updated),
      failed: 'Salvataggio non riuscito',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final isMe = ref.watch(currentUserIdProvider) == widget.member.id;
    final promoting = !_wasDirettivo && _role == ClubRole.direttivo;
    final demoting = _wasDirettivo && _role != ClubRole.direttivo;
    return EditorSheet(
      title: 'Modifica membro',
      changed: changed,
      saving: saving,
      error: error,
      fields: [
        // I limiti sono quelli della tabella `profiles`.
        TextField(
          controller: _name,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Nome'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _gamertag,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Gamertag'),
        ),
        const SizedBox(height: 12),
        FieldRow(
          flex: const [5, 3],
          fields: [
            DropdownButtonFormField<String>(
              initialValue: _position,
              decoration: const InputDecoration(labelText: 'Ruolo in campo'),
              items: [
                for (final p in fieldPositions)
                  DropdownMenuItem(value: p, child: Text(p)),
              ],
              onChanged: (v) => setState(() => _position = v),
            ),
            TextField(
              controller: _number,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              decoration: const InputDecoration(labelText: 'Numero'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Ruolo nel club'),
        const SizedBox(height: 8),
        SegmentedButton<ClubRole>(
          segments: [
            for (final (role, name) in const [
              (ClubRole.giocatore, 'Giocatore'),
              (ClubRole.direttivo, 'Direttivo'),
            ])
              ButtonSegment(
                value: role,
                // Con il testo grande si stringe invece di spezzarsi.
                label: FittedBox(fit: BoxFit.scaleDown, child: Text(name)),
              ),
          ],
          selected: {_role == ClubRole.pending ? ClubRole.giocatore : _role},
          onSelectionChanged: (s) => setState(() {
            _role = s.first;
            error = null;
          }),
        ),
        if (_role == ClubRole.direttivo) ...[
          const SizedBox(height: 12),
          Text(
            'Ruoli nel Direttivo (almeno uno)',
            style: TextStyle(fontSize: 14, color: p.textMuted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final r in DirettivoRole.values)
                FilterChip(
                  label: Text(r.label),
                  selected: _labels.contains(r),
                  onSelected: (on) => setState(() {
                    on ? _labels.add(r) : _labels.remove(r);
                    error = null;
                  }),
                ),
            ],
          ),
        ],
        if (promoting || demoting) ...[
          const SizedBox(height: 8),
          Text(
            promoting
                ? 'Con la promozione avrà tutti i poteri del Direttivo: rosa, '
                      'formazione, risultati, presenze di tutti, regolamento e '
                      'Sala Direttivo. Lo saprà dalla Sala Direttivo.'
                : 'Tornerà giocatore e perderà i poteri del Direttivo.',
            style: TextStyle(fontSize: 14, color: p.textMuted),
          ),
        ],
        const SizedBox(height: 16),
        const Text('Squadra (una o entrambe)'),
        const SizedBox(height: 8),
        TeamsPicker(
          value: _teams,
          onChanged: (t) => setState(() => _teams = t),
        ),
        const SizedBox(height: 12),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_rounded),
          title: const Text("Data d'ingresso"),
          subtitle: Text(DateFormat('d MMMM yyyy', 'it').format(_joinedAt)),
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _joinedAt,
              firstDate: DateTime(2015),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (picked != null) setState(() => _joinedAt = picked);
          },
        ),
      ],
      actions: [
        FilledButton(
          onPressed: saving ? null : _save,
          child: const Text('Salva'),
        ),
        if (widget.member.avatarPath != null && !isMe)
          TextButton(
            onPressed: saving ? null : _confirmRemovePhoto,
            child: const Text('Togli la foto del profilo'),
          ),
        if (!isMe) ...[
          TextButton(
            onPressed: saving ? null : () => _confirmRemove(context),
            child: Text(
              'Rimuovi dalla rosa',
              style: TextStyle(color: p.danger),
            ),
          ),
          TextButton(
            onPressed: saving ? null : _delete,
            child: Text(
              'Elimina l\'account',
              style: TextStyle(color: p.danger),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Rimuovere dalla rosa?'),
        content: Text(
          '${widget.member.displayName} non potrà più accedere all\'app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: dangerButtonStyle(c),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Rimuovi'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await _save(active: false);
  }

  /// Moderazione: la foto sparisce dal profilo (e dallo Storage).
  Future<void> _confirmRemovePhoto() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Togliere la foto del profilo?'),
        content: Text(
          'Al posto della foto di ${widget.member.displayName} tornerà la '
          'sagoma grigia. Potrà caricarne un\'altra dalle Impostazioni.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Togli la foto'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final done = await saveAndClose(
      () => ref.read(rosaRepositoryProvider).removePhoto(widget.member),
      failed: 'Foto non tolta',
    );
    if (done) {
      messenger.showSnackBar(const SnackBar(content: Text('Foto tolta.')));
    }
  }

  Future<void> _delete() async {
    if (!await confirmDeleteAccount(context, widget.member) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final done = await saveAndClose(
      () => ref.read(rosaRepositoryProvider).deleteAccount(widget.member.id),
      failed: 'Account non eliminato',
    );
    if (done) messenger.showSnackBar(_accountDeleted(widget.member));
  }
}

SnackBar _accountDeleted(Member member) =>
    SnackBar(content: Text('Account di ${member.displayName} eliminato.'));

/// Doppia conferma prima di eliminare l'account di un membro: si spiega cosa sparisce
/// e si spunta "Ho capito" prima del pulsante.
Future<bool> confirmDeleteAccount(BuildContext context, Member member) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => _DeleteAccountDialog(member: member),
  );
  return ok ?? false;
}

/// Elimina l'account (solo Direttivo) e lo dice; false se non è riuscito.
Future<bool> deleteMemberAccount(
  BuildContext context,
  WidgetRef ref,
  Member member,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(rosaRepositoryProvider).deleteAccount(member.id);
    messenger.showSnackBar(_accountDeleted(member));
    return true;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(friendlyError(e, action: 'Account non eliminato')),
      ),
    );
    return false;
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.member});
  final Member member;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final name = widget.member.displayName;
    return AlertDialog(
      // Testo lungo: sui telefoni piccoli il contenuto scorre.
      scrollable: true,
      title: Text('Eliminare l\'account di $name?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'È definitivo: spariscono profilo, carta, foto, presenze e carte '
            'speciali di $name; i suoi messaggi restano senza nome. Per tornare '
            'nel club dovrà registrarsi di nuovo.\n\nSe vuoi solo tenerlo fuori '
            'per un po\', usa "Rimuovi dalla rosa".',
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            value: _understood,
            onChanged: (v) => setState(() => _understood = v ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Ho capito, è definitivo'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Annulla'),
        ),
        FilledButton(
          // Rosso del tema con il testo del colore di fondo: leggibile nei due temi.
          style: FilledButton.styleFrom(
            backgroundColor: p.danger,
            foregroundColor: p.bg,
          ),
          onPressed: _understood ? () => Navigator.pop(context, true) : null,
          child: const Text('Elimina l\'account'),
        ),
      ],
    );
  }
}
