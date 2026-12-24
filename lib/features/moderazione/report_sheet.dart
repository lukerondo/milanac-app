import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/theme.dart';
import '../../shared/editor_sheet.dart';
import '../../shared/ui.dart';
import '../chat/chat_repository.dart';
import '../chat/voice_player.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'moderation_repository.dart';

/// Segnala al Direttivo un messaggio ([message]) o una persona, poi ringrazia e propone di
/// bloccarla.
Future<void> showReport(
  BuildContext context, {
  required String memberId,
  required String name,
  ChatMessage? message,
}) async {
  final sent = await showEditorSheet<bool>(
    context,
    builder: (_) =>
        _ReportSheet(memberId: memberId, name: name, message: message),
  );
  if (sent != true || !context.mounted) return;
  final blocked =
      ProviderScope.containerOf(
        context,
        listen: false,
      ).read(blockedMembersProvider).value?.contains(memberId) ??
      false;
  final block = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Segnalazione inviata'),
      content: Text(
        blocked
            ? 'Grazie: il Direttivo la legge e decide che cosa fare.'
            : 'Grazie: il Direttivo la legge e decide che cosa fare. Se non vuoi '
                  'più vedere quello che scrive $name, tocca Blocca: non riceve '
                  'nessun avviso.',
      ),
      actions: [
        if (!blocked)
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Blocca'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Chiudi'),
        ),
      ],
    ),
  );
  if (block != true || !context.mounted) return;
  await setMemberBlocked(
    context,
    memberId: memberId,
    name: name,
    blocked: true,
  );
}

/// Spiega che cosa cambia e, con il sì, blocca [name]. Poi propone di segnalare al Direttivo
/// anche [message]: il blocco vale solo per chi lo mette, nessun altro lo vede.
Future<void> confirmBlock(
  BuildContext context, {
  required String memberId,
  required String name,
  ChatMessage? message,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Bloccare $name?'),
      content: Text(
        'Non vedi più i suoi messaggi, vocali e schemi in chat e non ti arrivano '
        'le notifiche. Restano gli avvisi ufficiali del Direttivo.\n\n'
        '$name non riceve nessun avviso.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Annulla'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Blocca'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await setMemberBlocked(
    context,
    memberId: memberId,
    name: name,
    blocked: true,
    onReport: () =>
        showReport(context, memberId: memberId, name: name, message: message),
  );
}

Future<void> setMemberBlocked(
  BuildContext context, {
  required String memberId,
  required String name,
  required bool blocked,
  VoidCallback? onReport,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await container.read(chatRepositoryProvider).setBlocked(memberId, blocked);
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          friendlyError(
            e,
            action: blocked ? 'Blocco non riuscito' : 'Sblocco non riuscito',
          ),
        ),
      ),
    );
    return;
  }
  container.invalidate(blockedMembersProvider);
  // Il vocale in ascolto potrebbe essere il suo.
  if (blocked) container.read(voicePlayerProvider.notifier).stop();
  Haptics.confirm();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        blocked
            ? 'Hai bloccato $name. Si sblocca da Impostazioni, Persone bloccate.'
            : 'Hai sbloccato $name: rivedi i suoi messaggi.',
      ),
      // Con un pulsante l'avviso resterebbe lì finché non lo si tocca, sopra la riga
      // di scrittura: se ne va da solo, dopo il tempo di leggerlo.
      persist: false,
      duration: Duration(seconds: onReport == null ? 4 : 8),
      action: onReport == null
          ? null
          : SnackBarAction(
              label: 'Segnala',
              // La pagina da cui si è bloccato può essere già chiusa.
              onPressed: () {
                if (context.mounted) onReport();
              },
            ),
    ),
  );
}

/// "Segnala" e "Blocca" sulla carta di un compagno (non sulla propria).
class MemberSafetyMenu extends ConsumerWidget {
  const MemberSafetyMenu({super.key, required this.memberId});
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref
        .watch(rosaProvider)
        .value
        ?.where((m) => m.id == memberId)
        .firstOrNull
        ?.displayName;
    if (name == null || memberId == ref.watch(currentUserIdProvider)) {
      return const SizedBox.shrink();
    }
    final blocked =
        ref.watch(blockedMembersProvider).value?.contains(memberId) ?? false;
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Segnala o blocca',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => showReport(context, memberId: memberId, name: name),
          child: Text('Segnala $name'),
        ),
        PopupMenuItem(
          value: () => blocked
              ? setMemberBlocked(
                  context,
                  memberId: memberId,
                  name: name,
                  blocked: false,
                )
              : confirmBlock(context, memberId: memberId, name: name),
          child: Text('${blocked ? 'Sblocca' : 'Blocca'} $name'),
        ),
      ],
    );
  }
}

/// Il foglio con il motivo e, se serve, due parole in più.
class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({
    required this.memberId,
    required this.name,
    required this.message,
  });
  final String memberId;
  final String name;
  final ChatMessage? message;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  final _note = TextEditingController();
  ReportReason? _reason;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) {
      setState(() => _error = 'Scegli il motivo.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(moderationRepositoryProvider)
          .report(
            memberId: widget.memberId,
            message: widget.message,
            reason: reason,
            note: _note.text.trim(),
          );
      // Chi è del Direttivo la trova subito tra le cose da fare.
      ref.invalidate(reportsProvider);
      Haptics.confirm();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyError(e, action: 'Segnalazione non inviata');
        });
      }
    }
  }

  /// Chi legge la segnalazione: mai chi è segnalato, se nel Direttivo c'è qualcun altro.
  String _readers() {
    final direttivo = [
      for (final m in ref.watch(rosaProvider).value ?? const <Member>[])
        if (m.active && m.role == ClubRole.direttivo) m.id,
    ];
    if (!direttivo.contains(widget.memberId)) {
      return 'La legge solo il Direttivo, con il tuo nome.';
    }
    return direttivo.length > 1
        ? 'La leggono solo gli altri del Direttivo, con il tuo nome.'
        : 'Nel Direttivo adesso c\'è solo ${widget.name}: la legge chi stai '
              'segnalando, con il tuo nome.';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final message = widget.message;
    final readers = _readers();
    return EditorSheet(
      title: message == null
          ? 'Segnala ${widget.name}'
          : 'Segnala il messaggio',
      changed: () => _note.text.trim().isNotEmpty,
      saving: _saving,
      error: _error,
      fields: [
        if (message == null)
          Text(
            'Per la foto, il nome, il motto o come si comporta nella stanza vocale. '
            'Un messaggio si segnala tenendolo premuto in chat.',
            style: TextStyle(fontSize: 15, color: p.textSecondary),
          )
        else
          ReportedContent(text: '${widget.name}: ${message.summary}'),
        const SizedBox(height: 16),
        const SectionLabel('Che cosa non va'),
        const SizedBox(height: 4),
        RadioGroup<ReportReason>(
          groupValue: _reason,
          onChanged: (r) => setState(() {
            _reason = r;
            _error = null;
          }),
          child: Column(
            children: [
              for (final r in ReportReason.values)
                RadioListTile(
                  value: r,
                  title: Text(r.label, style: const TextStyle(fontSize: 16)),
                  contentPadding: EdgeInsets.zero,
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          minLines: 1,
          maxLines: 4,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Vuoi aggiungere qualcosa? (facoltativo)',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '$readers ${widget.name} non riceve nessun avviso.',
          style: TextStyle(fontSize: 14, color: p.textSecondary),
        ),
      ],
      actions: [
        FilledButton(
          onPressed: _saving ? null : _send,
          child: const Text('Invia la segnalazione'),
        ),
      ],
    );
  }
}

/// Quello che si segnala, in un riquadro come le citazioni della chat.
class ReportedContent extends StatelessWidget {
  const ReportedContent({super.key, required this.text, this.maxLines = 4});
  final String text;

  /// null: per intero (chi decide deve leggere tutto).
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.surfaceHigher,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        style: TextStyle(fontSize: 15, color: p.text),
      ),
    );
  }
}
