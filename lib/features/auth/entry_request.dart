import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/providers.dart';
import '../../core/config.dart';
import '../../core/local_flags.dart';
import '../../core/push/device_tokens.dart';
import '../../core/theme.dart';

/// La richiesta d'ingresso in sospeso, segnata su questo dispositivo. Il rifiuto elimina
/// l'account: sul server non resta niente da leggere e del profilo cancellato il tempo reale
/// non avvisa. Con il segno si sa a chi dirlo, anche dalla pagina di accesso.
class EntryRequest {
  EntryRequest(this._ref);
  final Ref _ref;

  /// L'id di chi aspetta; vuoto quando qui non aspetta più nessuno.
  static const key = 'richiesta_ingresso';

  LocalFlags get _flags => _ref.read(localFlagsProvider);

  Future<void> remember(String userId) => _flags.setString(key, userId);

  /// Accettato, uscito o account eliminato da sé.
  Future<void> forget() => _flags.setString(key, '');

  /// true solo se il server conferma che l'account di chi aspettava non c'è più: senza rete,
  /// o con un server da aggiornare, non si dà una brutta notizia per sbaglio.
  Future<bool> refused() async {
    final id = await _flags.getString(key) ?? '';
    if (id.isEmpty) return false;
    try {
      return !await _ref.read(authRepositoryProvider).accountExists(id);
    } catch (e) {
      debugPrint('Richiesta d\'ingresso non controllata: $e');
      return false;
    }
  }
}

final entryRequestProvider = Provider<EntryRequest>(EntryRequest.new);

/// Se la richiesta fatta da questo dispositivo è stata rifiutata.
final entryRefusedProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(entryRequestProvider).refused(),
);

/// Lo stesso per la pagina di accesso, che lo chiede da capo: chi ha letto il rifiuto e tocca
/// "Esci" non lo ritrova lì, e chi entra con un altro account non se lo porta dietro.
final _refusedAtLoginProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(entryRequestProvider).refused(),
);

const entryRefusedTitle = 'La tua richiesta non è stata accettata';

/// Con l'email del club, se c'è: chi arriva dai negozi può non conoscere nessuno.
String entryRefusedText([String email = AppConfig.contactEmail]) =>
    'Il tuo account è stato eliminato. '
    '${email.isEmpty ? 'Se pensi a un errore, parlane con qualcuno del Direttivo.' : 'Per chiarimenti scrivi a $email.'}';

/// La risposta è stata no: da qui si può solo uscire.
class EntryRefused extends ConsumerWidget {
  const EntryRefused({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Image.asset('assets/images/stemma_256.png', height: 96),
              ),
              const SizedBox(height: 20),
              Semantics(
                header: true,
                child: Text(
                  entryRefusedTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                entryRefusedText(),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 24),
              const LeaveButton(),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Esci" di chi non è ancora dentro: la richiesta su questo dispositivo è chiusa.
class LeaveButton extends ConsumerWidget {
  const LeaveButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => OutlinedButton.icon(
    onPressed: () async {
      await ref.read(entryRequestProvider).forget();
      if (context.mounted) await logout(ref);
    },
    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
    icon: const Icon(Icons.logout_rounded),
    label: const Text('Esci'),
  );
}

/// Il rifiuto detto dalla pagina di accesso: capita a chi riapre l'app quando la sessione è
/// già chiusa. Si toglie con la X.
class EntryRefusedNotice extends ConsumerWidget {
  const EntryRefusedNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!(ref.watch(_refusedAtLoginProvider).value ?? false)) {
      return const SizedBox.shrink();
    }
    final p = context.pal;
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 14),
      decoration: BoxDecoration(
        color: p.surfaceHigher,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.importantBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entryRefusedTitle,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entryRefusedText(),
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Chiudi',
            icon: const Icon(Icons.close_rounded),
            color: p.textSecondary,
            onPressed: () async {
              await ref.read(entryRequestProvider).forget();
              ref.invalidate(_refusedAtLoginProvider);
            },
          ),
        ],
      ),
    );
  }
}
