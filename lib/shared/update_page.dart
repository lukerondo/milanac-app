import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_version.dart';
import '../core/theme.dart';
import '../features/auth/gate_ui.dart';
import 'shared_links.dart';
import 'ui.dart';

/// "Aggiorna l'app": questa versione è troppo vecchia per il club ([updateRequiredProvider]).
/// Da qui si va solo a prendere quella nuova.
class UpdatePage extends ConsumerWidget {
  const UpdatePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(updateSourceProvider);
    final version = ref.watch(appVersionProvider);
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
                          child: Semantics(
                            header: true,
                            child: const GateTitle(
                              'Aggiorna l\'app',
                              size: 24,
                              gold: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Questa versione è troppo vecchia per il club. Prendi '
                          'quella nuova: ci vuole un minuto e non perdi niente.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: p.text,
                            fontSize: 16,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 24),
                        PrimaryButton(
                          label: source.button,
                          icon: Icons.system_update_rounded,
                          onPressed: () =>
                              openExternalLink(source.url.toString()),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          source.help,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 15,
                            height: 1.4,
                          ),
                        ),
                        if (version != null) ...[
                          const SizedBox(height: 20),
                          Text(
                            'Adesso hai la versione $version',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted, fontSize: 14),
                          ),
                        ],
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
