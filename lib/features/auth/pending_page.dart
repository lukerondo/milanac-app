import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/push/device_tokens.dart';
import '../../core/theme.dart';
import '../../shared/ui.dart';
import '../walkout/celebrations.dart';
import 'gate_ui.dart';

/// Fuori dal club finché il Direttivo non decide:
/// - richiesta d'ingresso fatta (regolamento accettato): si aspetta che un membro del
///   Direttivo la accetti da Rosa e squadre;
/// - account rimosso o sospeso: si aspetta che venga riattivato (Rosa e squadre →
///   Rimossi → Riattiva).
/// Il profilo è ascoltato in tempo reale, quindi la pagina si sblocca da sola.
class PendingPage extends ConsumerWidget {
  const PendingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Accettato mentre aspettava: la Home si apre sotto la copertura e parte il walkout
    // con la sua carta, come per chi entra accettando il regolamento.
    ref.listen<AsyncValue<Profile?>>(profileProvider, (prev, next) {
      final before = prev?.value;
      final now = next.value;
      if (before != null &&
          before.role == ClubRole.pending &&
          (now?.isApproved ?? false)) {
        ref.read(entranceProvider.notifier).begin();
      }
    });
    final profile = ref.watch(profileProvider).value;
    final waiting = profile?.awaitingApproval ?? false;
    final p = context.pal;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const GoldRule(),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(28),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Image.asset(
                            'assets/images/stemma_256.png',
                            height: 96,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Center(
                          child: GateTitle(
                            profile == null
                                ? 'Account non attivo'
                                : 'Ciao ${profile.displayName}',
                            size: 24,
                            gold: true,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: waiting ? p.accentTint : p.dangerBg,
                            borderRadius: BorderRadius.circular(16),
                            border: waiting
                                ? Border.all(color: p.accentTintBorder)
                                : null,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                waiting
                                    ? Icons.hourglass_top_rounded
                                    : Icons.block_rounded,
                                color: waiting ? p.accentText : p.danger,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  waiting
                                      ? 'Richiesta inviata. Un membro del '
                                            'Direttivo deve accettare il tuo '
                                            'ingresso nel club: appena lo fa, '
                                            'questa pagina si sblocca da sola e '
                                            'parte la tua carta.'
                                      : 'Il tuo account è stato rimosso o '
                                            'sospeso dal Direttivo. Chiedi a un '
                                            'membro del Direttivo di riattivarlo '
                                            'da Rosa e squadre: appena lo fa, '
                                            'questa pagina si sblocca da sola.',
                                  style: TextStyle(
                                    color: p.text,
                                    fontSize: 15,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (waiting) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Se ci mette troppo, scrivi a qualcuno del Direttivo.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted, fontSize: 14),
                          ),
                        ],
                        const SizedBox(height: 20),
                        OutlinedButton.icon(
                          onPressed: () => logout(ref),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          icon: const Icon(Icons.logout_rounded),
                          label: const Text('Esci'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
