import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/providers.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../shared/gold_loader.dart';
import 'entry_request.dart';

/// Che cosa succede eliminando il proprio account: le stesse cose scritte nella privacy e in
/// `sito/elimina-account.html`, e quelle che fa davvero `erase_account` nel database.
const deleteAccountText =
    'Cancelliamo per sempre l\'account, il profilo con la foto e la carta, le presenze e tutto '
    'quello che hai scritto in chat, foto e vocali compresi. Spariscono anche i messaggi '
    'automatici su di te.\n\n'
    'Eventi, risultati e formazioni del club restano, senza dire che li hai creati tu.\n\n'
    'Per rientrare dovrai iscriverti di nuovo.';

/// In demo non c'è un account da cui uscire o da eliminare (nei test si accende).
final hasAccountProvider = Provider<bool>((_) => !AppConfig.isDemo);

/// Elimina il proprio account, dopo una conferma. La stessa strada da Impostazioni e per chi
/// non è ancora dentro (iscrizione, regolamento, attesa).
Future<void> deleteMyAccount(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _DeleteAccountDialog(),
);

/// "Elimina il mio account", in piccolo sotto le altre azioni.
class DeleteAccountButton extends ConsumerWidget {
  const DeleteAccountButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(hasAccountProvider)
      ? Center(
          child: TextButton(
            onPressed: () => deleteMyAccount(context),
            style: TextButton.styleFrom(
              foregroundColor: context.pal.danger,
              minimumSize: const Size(48, 48),
            ),
            child: const Text('Elimina il mio account'),
          ),
        )
      : const SizedBox.shrink();
}

class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Se ne va da sé: la pagina di accesso non deve parlargli di un rifiuto.
      await ref.read(entryRequestProvider).forget();
      await ref.read(authRepositoryProvider).deleteAccount();
      // La sessione si è chiusa: di solito il router ha già portato all'accesso, e questa
      // finestra è sparita con la sua pagina.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = friendlyError(e, action: 'Eliminazione non riuscita');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        // Testo lungo: sui telefoni piccoli scorre.
        scrollable: true,
        title: const Text('Eliminare il tuo account?'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(deleteAccountText),
            if (_error case final error?) ...[
              const SizedBox(height: 14),
              Text(error, style: TextStyle(color: context.pal.danger)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: _busy ? null : _delete,
            child: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: GoldLoader(size: 18),
                  )
                : const Text('Elimina'),
          ),
        ],
      ),
    );
  }
}
