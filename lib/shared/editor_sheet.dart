import 'package:flutter/material.dart';

import '../core/errors.dart';
import '../core/haptics.dart';
import '../core/theme.dart';

/// Un foglio dove si scrive qualcosa: si chiude dalla X, toccando fuori o con "indietro", mai
/// trascinandolo per sbaglio mentre si scorre. Copre anche la barra delle schede: cambiando
/// scheda a metà, quello che si è scritto andrebbe perso. Dentro va un [EditorSheet].
Future<T?> showEditorSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  useRootNavigator: true,
  enableDrag: false,
  showDragHandle: false,
  builder: builder,
);

/// Il contenuto di un foglio di modifica, uguale in tutta l'app: titolo e X fermi in alto, i
/// campi che scorrono, l'errore sopra il pulsante (un avviso in basso resterebbe sotto il
/// foglio) e la domanda "Uscire senza salvare?" se si è già scritto qualcosa.
class EditorSheet extends StatelessWidget {
  const EditorSheet({
    super.key,
    required this.title,
    required this.fields,
    required this.changed,
    this.saving = false,
    this.error,
    this.actions = const [],
  });

  /// In maiuscolo: "Nuovo evento".
  final String title;
  final List<Widget> fields;

  /// C'è qualcosa di non salvato? Chiesto solo quando si prova a uscire.
  final bool Function() changed;

  /// Salvataggio in corso: il foglio non si chiude a metà.
  final bool saving;
  final String? error;

  /// Il pulsante che salva e, sotto, le altre azioni ("Elimina").
  final List<Widget> actions;

  Future<void> _leave(BuildContext context) async {
    if (saving) return;
    final navigator = Navigator.of(context);
    if (changed() && !await confirmLeave(context)) return;
    if (context.mounted) navigator.pop();
  }

  /// "Uscire senza salvare?": anche per le pagine intere dove si scrive.
  static Future<bool> confirmLeave(BuildContext context) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Uscire senza salvare?'),
          content: const Text('Quello che hai scritto va perso.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Continua a scrivere'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Esci'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave(context);
      },
      child: SafeArea(
        top: false,
        child: Padding(
          // La tastiera spinge su il foglio: il pulsante resta raggiungibile.
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title.toUpperCase(),
                          style: TextStyle(
                            fontFamily: sportFont,
                            fontWeight: FontWeight.w600,
                            fontSize: 22,
                            letterSpacing: .5,
                            color: p.text,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Chiudi',
                      onPressed: saving ? null : () => _leave(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Mentre salva i campi sono fermi: un calendario o un orologio aperto
                      // adesso si chiuderebbe al posto del foglio, che resterebbe bloccato.
                      AbsorbPointer(
                        absorbing: saving,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: fields,
                        ),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        // Portato in vista da solo: chi ha salvato vede subito perché no.
                        _InView(
                          key: ValueKey(error),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              error!,
                              style: TextStyle(fontSize: 15, color: p.danger),
                            ),
                          ),
                        ),
                      ],
                      if (actions.isNotEmpty) const SizedBox(height: 18),
                      for (final (i, a) in actions.indexed) ...[
                        if (i > 0) const SizedBox(height: 6),
                        a,
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lo stato di un foglio di modifica, da passare a [EditorSheet]: se è cambiato qualcosa, il
/// salvataggio in corso e l'errore.
mixin EditorSheetState<W extends StatefulWidget> on State<W> {
  bool saving = false;
  String? error;

  /// Quello che c'è scritto adesso, in valori che si confrontano con `==`: un record di
  /// testi, numeri e date (gli elenchi vanno uniti in un testo).
  Object written();
  late final Object _before;

  bool changed() => written() != _before;

  @override
  void initState() {
    super.initState();
    _before = written();
  }

  /// Quello che non va prima ancora di salvare.
  void showError(String message) => setState(() => error = message);

  /// Salva (o elimina) e chiude il foglio, che restituisce il risultato di [action]. Se non
  /// riesce resta aperto, con quello che si è scritto e il motivo. true = fatto.
  Future<bool> saveAndClose(
    Future<Object?> Function() action, {
    required String failed,
  }) async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final result = await action();
      Haptics.confirm();
      if (mounted) Navigator.of(context).pop(result);
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = friendlyError(e, action: failed);
        });
      }
      return false;
    }
  }
}

/// Appena compare, scorre fino a farsi vedere.
class _InView extends StatefulWidget {
  const _InView({super.key, required this.child});
  final Widget child;

  @override
  State<_InView> createState() => _InViewState();
}

class _InViewState extends State<_InView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Scrollable.ensureVisible(
          context,
          alignment: .5,
          duration: const Duration(milliseconds: 200),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
