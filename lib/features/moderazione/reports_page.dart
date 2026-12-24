import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart' show ContentWidth;
import '../../shared/async_view.dart';
import '../../shared/editor_sheet.dart';
import '../../shared/member_photo.dart';
import '../../shared/ui.dart';
import '../carta/carta_page.dart' show openPlayerCard;
import '../chat/chat_repository.dart';
import '../chat/chat_widgets.dart' show chatWhen;
import '../lavagna/full_page.dart';
import '../rosa/rosa_repository.dart';
import 'moderation_repository.dart';
import 'report_sheet.dart';

/// Le segnalazioni dei membri: che cosa, di chi, perché, e la decisione del Direttivo. Si
/// apre dalla Sala Direttivo, dal messaggio automatico e dalla notifica.
class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  @override
  void initState() {
    super.initState();
    // Quelle già caricate possono essere vecchie: l'app era in secondo piano, o un altro
    // del Direttivo ha appena deciso.
    if (ref.read(reportsProvider).hasValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.invalidate(reportsProvider);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Aperta da una notifica è l'unica pagina: indietro porta alla Sala Direttivo invece di
    // chiudere l'app.
    final only = ModalRoute.of(context)?.isFirst ?? false;
    return PopScope(
      canPop: !only,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/direttivo');
      },
      child: Scaffold(
        appBar: fullPageBar(context, title: 'SEGNALAZIONI'),
        body: ContentWidth(
          child: AsyncView(
            value: ref.watch(reportsProvider),
            onRetry: () => ref.invalidate(reportsProvider),
            action: 'Segnalazioni non caricate',
            data: _content,
          ),
        ),
      ),
    );
  }

  Widget _content(List<ContentReport> reports) {
    final p = context.pal;
    final cases = reportCases(reports);
    final open = [
      for (final c in cases)
        if (c.first.isOpen) c,
    ];
    final closed = [
      for (final c in cases)
        if (!c.first.isOpen) c.first,
    ]..sort((a, b) => b.handledAt!.compareTo(a.handledAt!));
    final words = ref.watch(bannedWordsProvider).value;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Text(
          open.isEmpty
              ? 'Niente da guardare. Quando un membro segnala un messaggio o una '
                    'persona, la trovi qui.'
              : 'Le vede solo il Direttivo. Chi è segnalato non riceve nessun avviso.',
          style: TextStyle(fontSize: 15, color: p.textSecondary),
        ),
        for (final c in open) ...[
          const SizedBox(height: 16),
          _CaseCard(key: ValueKey(c.first.id), reports: c),
        ],
        if (closed.isNotEmpty) ...[
          const SizedBox(height: 24),
          const SectionLabel('Già decise'),
          const SizedBox(height: 8),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, r) in closed.take(20).indexed) ...[
                  if (i > 0) const Divider(height: 1, indent: 16),
                  _ClosedRow(report: r),
                ],
              ],
            ),
          ),
        ],
        if (words != null) ...[
          const SizedBox(height: 24),
          const SectionLabel('Chat'),
          const SizedBox(height: 8),
          AppCard(
            onTap: () => showEditorSheet<void>(
              context,
              builder: (_) => _BannedWordsEditor(words: words),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Parole non ammesse',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        words.isEmpty
                            ? 'Nessuna: in chat si scrive liberamente'
                            : words.join(', '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: p.textMuted),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// I nomi di un membro nelle segnalazioni; chi non ha più l'account resta "Ex membro".
String _nameOf(WidgetRef ref, String? id) =>
    ref
        .watch(rosaProvider)
        .value
        ?.where((m) => m.id == id)
        .firstOrNull
        ?.displayName ??
    'Ex membro';

/// Una cosa segnalata, da decidere: di chi, che cosa, chi l'ha segnalata e perché.
class _CaseCard extends ConsumerStatefulWidget {
  const _CaseCard({super.key, required this.reports});

  /// Le segnalazioni dello stesso messaggio, o quella di una persona.
  final List<ContentReport> reports;

  @override
  ConsumerState<_CaseCard> createState() => _CaseCardState();
}

class _CaseCardState extends ConsumerState<_CaseCard> {
  bool _saving = false;

  Future<void> _decide(ReportAction action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await ref
          .read(moderationRepositoryProvider)
          .resolve(widget.reports.first.id, action);
      Haptics.confirm();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(friendlyError(e, action: 'Decisione non salvata')),
        ),
      );
    }
    if (!mounted) return;
    setState(() => _saving = false);
    // Anche dopo un errore: forse ha già deciso un altro.
    ref.invalidate(reportsProvider);
  }

  Future<bool> _sure(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              style: dangerButtonStyle(c),
              onPressed: () => Navigator.pop(c, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _deleteMessage() async {
    if (await _sure(
          'Eliminare il messaggio?',
          'Sparisce per tutti e non si può recuperare.',
          'Elimina',
        ) &&
        mounted) {
      await _decide(ReportAction.elimina, 'Messaggio eliminato.');
    }
  }

  Future<void> _suspend(String name, {required bool withMessage}) async {
    if (await _sure(
          'Sospendere $name?',
          'Non entra più nell\'app finché il Direttivo non lo riattiva da Rosa e '
              'squadre, tra i Rimossi.'
              '${withMessage ? ' Il messaggio segnalato viene eliminato.' : ''}',
          'Sospendi',
        ) &&
        mounted) {
      await _decide(ReportAction.sospendi, '$name non può più entrare.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final first = widget.reports.first;
    final name = _nameOf(ref, first.memberId);
    final member = ref
        .watch(rosaProvider)
        .value
        ?.where((m) => m.id == first.memberId)
        .firstOrNull;
    final channel = ref
        .watch(channelsProvider)
        .value
        ?.where((c) => c.id == first.channelId)
        .firstOrNull;
    final messageId = first.messageId;
    final muted = TextStyle(fontSize: 14, color: p.textMuted);
    return AppCard(
      important: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (member != null) ...[
                MemberAvatar(member: member, radius: 20),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: p.text,
                      ),
                    ),
                    Text(
                      first.aboutMessage
                          ? 'Messaggio in ${channel?.name ?? 'chat'}, '
                                '${chatWhen(first.messageAt!, withTime: true)}'
                          : 'Segnalata la persona, non un messaggio',
                      style: muted,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (first.aboutMessage) ...[
            const SizedBox(height: 12),
            ReportedContent(text: first.content, maxLines: null),
            if (messageId == null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('In chat non c\'è già più.', style: muted),
              ),
          ],
          // Prima di decidere: il messaggio con quello che c'è intorno, o la carta.
          if (messageId != null && channel != null)
            _Link(
              'Apri nella chat',
              onTap: () =>
                  context.push('/chat/${channel.slug}?messaggio=$messageId'),
            )
          else if (!first.aboutMessage && member != null)
            _Link(
              'Apri la carta',
              onTap: () => openPlayerCard(context, member.id),
            ),
          for (final r in widget.reports) ...[
            const SizedBox(height: 12),
            _ReportLine(report: r),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (messageId != null)
                FilledButton(
                  onPressed: _saving ? null : _deleteMessage,
                  child: const Text('Elimina il messaggio'),
                ),
              if (member?.active ?? false)
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _suspend(name, withMessage: messageId != null),
                  child: const Text('Sospendi'),
                ),
              OutlinedButton(
                onPressed: _saving
                    ? null
                    : () => _decide(
                        ReportAction.archivia,
                        'Segnalazione archiviata.',
                      ),
                child: const Text('Archivia'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.text, {required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      style: TextButton.styleFrom(padding: EdgeInsets.zero),
      onPressed: onTap,
      child: Text(text),
    ),
  );
}

/// Chi ha segnalato, quando, perché e la sua nota.
class _ReportLine extends ConsumerWidget {
  const _ReportLine({required this.report});
  final ContentReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.flag_rounded, size: 18, color: p.accentText),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                report.reason.label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
              if (report.note.isNotEmpty)
                Text(
                  report.note,
                  style: TextStyle(fontSize: 15, color: p.textSecondary),
                ),
              Text(
                'Da ${_nameOf(ref, report.reporterId)}, '
                '${chatWhen(report.createdAt, withTime: true)}',
                style: TextStyle(fontSize: 13, color: p.textMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Una segnalazione già decisa: di chi, che cosa si è deciso, chi e quando.
class _ClosedRow extends ConsumerWidget {
  const _ClosedRow({required this.report});
  final ContentReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final outcome = switch (report.outcome) {
      ReportAction.elimina => 'Messaggio eliminato',
      ReportAction.sospendi => 'Sospeso',
      _ => 'Archiviata',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_nameOf(ref, report.memberId)}: ${report.reason.label}',
            style: TextStyle(fontSize: 15, color: p.text),
          ),
          Text(
            '$outcome da ${_nameOf(ref, report.handledBy)}, '
            '${chatWhen(report.handledAt!, withTime: true)}',
            style: TextStyle(fontSize: 13, color: p.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Le parole che in chat non si possono scrivere, una per riga.
class _BannedWordsEditor extends ConsumerStatefulWidget {
  const _BannedWordsEditor({required this.words});
  final List<String> words;

  @override
  ConsumerState<_BannedWordsEditor> createState() => _BannedWordsEditorState();
}

class _BannedWordsEditorState extends ConsumerState<_BannedWordsEditor> {
  late final _text = TextEditingController(text: widget.words.join('\n'));
  late final String _before = _text.text;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _before;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(moderationRepositoryProvider)
          .setBannedWords(_text.text.split(RegExp(r'[\n,;]')));
      ref.invalidate(bannedWordsProvider);
      Haptics.confirm();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyError(e, action: 'Elenco non salvato');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => EditorSheet(
    title: 'Parole non ammesse',
    changed: () => _text.text != _before,
    saving: _saving,
    error: _error,
    fields: [
      Text(
        'Un messaggio con una di queste parole non parte, per nessuno: chi scrive '
        'lo vede subito e può cambiarla. Valgono solo le parole intere: scrivi '
        'anche i plurali.',
        style: TextStyle(fontSize: 15, color: context.pal.textSecondary),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _text,
        minLines: 5,
        maxLines: 10,
        autocorrect: false,
        decoration: const InputDecoration(
          labelText: 'Una parola per riga',
          alignLabelWithHint: true,
        ),
      ),
    ],
    actions: [
      FilledButton(
        onPressed: _saving ? null : _save,
        child: const Text('Salva'),
      ),
    ],
  );
}
