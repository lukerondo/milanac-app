import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/providers.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart' show WideContentWidth;
import '../../shared/async_view.dart';
import '../../shared/big_text.dart';
import '../../shared/editor_sheet.dart';
import '../../shared/ui.dart';
import '../auth/gate_ui.dart';
import '../lavagna/full_page.dart' show dangerButtonStyle;
import 'rules_reader.dart';
import 'rules_repository.dart';

/// Editor del Direttivo: la bozza degli articoli, da pubblicare come nuova versione.
class RulesEditorPage extends ConsumerStatefulWidget {
  const RulesEditorPage({super.key, this.firstTime = false});

  /// Primo ingresso del Direttivo senza regolamento pubblicato: spiega cosa fare,
  /// si può rimandare e, pubblicato, si va alla Home.
  final bool firstTime;

  @override
  ConsumerState<RulesEditorPage> createState() => _RulesEditorPageState();
}

class _RulesEditorPageState extends ConsumerState<RulesEditorPage> {
  bool _publishing = false;

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _edit([RulesArticle? article, int? count]) => showEditorSheet(
    context,
    builder: (_) => _ArticleEditor(article: article, nextOrder: count ?? 0),
  );

  Future<void> _delete(RulesArticle a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Eliminare "${a.title}"?'),
        content: const Text('Sparirà dalla prossima versione pubblicata.'),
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
    if (ok != true || a.id == null) return;
    try {
      await ref.read(rulesRepositoryProvider).deleteArticle(a.id!);
      ref.invalidate(rulesDraftProvider);
    } catch (e) {
      _toast(friendlyError(e, action: 'Eliminazione non riuscita'));
    }
  }

  Future<void> _reorder(List<RulesArticle> list, int from, int to) async {
    final items = List.of(list);
    final item = items.removeAt(from);
    items.insert(to, item);
    try {
      await ref.read(rulesRepositoryProvider).reorder(items);
      ref.invalidate(rulesDraftProvider);
    } catch (e) {
      _toast(friendlyError(e, action: 'Riordino non riuscito'));
    }
  }

  Future<void> _publish() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Pubblicare la nuova versione?'),
        content: const Text(
          'Tutti i membri dovranno leggere e accettare di nuovo il regolamento: '
          'chi ha l\'app aperta lo vede subito, gli altri appena la aprono.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Pubblica'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _publishing = true);
    try {
      final n = await ref.read(rulesRepositoryProvider).publish();
      if (!mounted) return;
      // Chi pubblica risulta averla accettata: profilo e versione si rileggono insieme,
      // così il router non lo manda ad accettare quello che ha appena scritto.
      ref.invalidate(profileProvider);
      ref.invalidate(latestRulesProvider);
      _toast('Versione $n pubblicata: tutti dovranno accettarla.');
      if (widget.firstTime) {
        context.go('/');
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        _toast(friendlyError(e, action: 'Pubblicazione non riuscita'));
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  Widget _body(List<RulesArticle> list) {
    const padding = EdgeInsets.fromLTRB(16, 12, 16, 96);
    // Scorre insieme agli articoli: con il testo grande da sola riempirebbe lo schermo.
    final intro = widget.firstTime ? const _FirstTimeIntro() : null;
    if (list.isEmpty) {
      return ListView(
        padding: padding,
        children: [
          ?intro,
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'Nessun articolo: aggiungi il primo e poi pubblica.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.pal.textMuted, fontSize: 16),
            ),
          ),
        ],
      );
    }
    return ReorderableListView.builder(
      padding: padding,
      header: intro,
      itemCount: list.length,
      onReorderItem: (from, to) => _reorder(list, from, to),
      itemBuilder: (context, i) {
        final a = list[i];
        return Padding(
          key: ValueKey(a.id ?? i),
          padding: const EdgeInsets.only(bottom: 8),
          child: AppCard(
            radius: 16,
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: ReorderableDragStartListener(
                index: i,
                child: const Icon(Icons.drag_handle_rounded),
              ),
              title: Text(a.title),
              subtitle: Text.rich(
                boldSpan(a.body),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'Azioni',
                onSelected: (v) =>
                    v == 'edit' ? _edit(a, list.length) : _delete(a),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Modifica')),
                  PopupMenuItem(value: 'delete', child: Text('Elimina')),
                ],
              ),
              onTap: () => _edit(a, list.length),
            ),
          ),
        );
      },
    );
  }

  /// "Più tardi" (anche con l'indietro di Android): si torna alla Home, o alla Sala
  /// Direttivo se si arriva dal suo promemoria (cioè se era già stato rimandato).
  void _later() {
    final fromReminder = ref.read(rulesWriteLaterProvider);
    ref.read(rulesWriteLaterProvider.notifier).postpone();
    context.go(fromReminder ? '/direttivo' : '/');
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(rulesDraftProvider);
    // L'editor iniziale si apre come unica pagina (dalla porta d'ingresso o con go dal
    // promemoria della Sala Direttivo): indietro vale "Più tardi" invece di chiudere
    // l'app.
    return PopScope(
      canPop: !widget.firstTime || !(ModalRoute.of(context)?.isFirst ?? false),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _later();
      },
      child: Scaffold(
        appBar: gateAppBar(
          title: widget.firstTime
              ? 'REGOLAMENTO D\'INGRESSO'
              : 'BOZZA DEL REGOLAMENTO',
          automaticallyImplyLeading: !widget.firstTime,
          actions: [
            // Il testo grande si ferma prima: accanto deve restare posto per il titolo.
            if (widget.firstTime)
              LimitedText(
                child: TextButton(
                  onPressed: _later,
                  style: TextButton.styleFrom(
                    foregroundColor: AppPalette.dark.textSecondary,
                  ),
                  child: const Text('Più tardi'),
                ),
              ),
            LimitedText(
              child: TextButton.icon(
                onPressed: _publishing ? null : _publish,
                style: TextButton.styleFrom(
                  foregroundColor: MilanacColors.goldLight,
                ),
                icon: const Icon(Icons.publish_rounded),
                label: const Text('PUBBLICA'),
              ),
            ),
          ],
        ),
        floatingActionButton: LimitedText(
          child: FloatingActionButton.extended(
            onPressed: () => _edit(null, draft.value?.length ?? 0),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Nuovo articolo'),
          ),
        ),
        body: WideContentWidth(
          child: AsyncView<List<RulesArticle>>(
            value: draft,
            action: 'Impossibile caricare la bozza',
            onRetry: () => ref.invalidate(rulesDraftProvider),
            data: _body,
          ),
        ),
      ),
    );
  }
}

/// Un articolo della bozza, nuovo o da modificare.
class _ArticleEditor extends ConsumerStatefulWidget {
  const _ArticleEditor({required this.article, required this.nextOrder});
  final RulesArticle? article;
  final int nextOrder;

  @override
  ConsumerState<_ArticleEditor> createState() => _ArticleEditorState();
}

class _ArticleEditorState extends ConsumerState<_ArticleEditor>
    with EditorSheetState {
  late final _title = TextEditingController(text: widget.article?.title);
  late final _body = TextEditingController(text: widget.article?.body);

  @override
  Object written() => (_title.text.trim(), _body.text.trim());

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) {
      return showError('Servono titolo e testo.');
    }
    await saveAndClose(() async {
      await ref
          .read(rulesRepositoryProvider)
          .saveArticle(
            RulesArticle(
              id: widget.article?.id,
              sortOrder: widget.article?.sortOrder ?? widget.nextOrder,
              title: title,
              body: body,
            ),
          );
      ref.invalidate(rulesDraftProvider);
      return null;
    }, failed: 'Salvataggio non riuscito');
  }

  @override
  Widget build(BuildContext context) => EditorSheet(
    title: widget.article == null ? 'Nuovo articolo' : 'Modifica articolo',
    changed: changed,
    saving: saving,
    error: error,
    fields: [
      TextField(
        controller: _title,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Titolo',
          hintText: 'Es. Art. 1 – Presenze',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _body,
        minLines: 5,
        maxLines: 14,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Testo',
          alignLabelWithHint: true,
          helperText: 'Per il grassetto: **testo**',
          helperMaxLines: 2,
        ),
      ),
    ],
    actions: [
      FilledButton(
        onPressed: saving ? null : _save,
        child: const Text('Salva'),
      ),
    ],
  );
}

/// Spiegazione per il primo del Direttivo che entra senza regolamento pubblicato.
class _FirstTimeIntro extends StatelessWidget {
  const _FirstTimeIntro();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AppCard(
      important: true,
      padding: const EdgeInsets.all(14),
      child: Text(
        'Benvenuto nel Direttivo! Il regolamento d\'ingresso non è ancora stato '
        'scritto e sei tra i primi a entrare: tocca a te. Aggiungi gli articoli '
        'con «Nuovo articolo» e premi PUBBLICA: da quel momento ogni membro '
        'dovrà leggerlo per almeno 2 minuti e accettarlo prima di usare l\'app. '
        'Se adesso non hai tempo, «Più tardi»: il promemoria resta nella Sala '
        'Direttivo.',
        style: TextStyle(color: context.pal.text, fontSize: 15, height: 1.4),
      ),
    ),
  );
}
