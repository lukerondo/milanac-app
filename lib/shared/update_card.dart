import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_version.dart';
import '../core/theme.dart';
import 'ui.dart';

/// "C'è una versione nuova": solo per chi ha l'APK scaricato dal link, che da solo non si
/// aggiorna. Tocca per scaricarla, poi si installa sopra quella vecchia.
class UpdateCard extends ConsumerWidget {
  const UpdateCard({super.key, this.padding = EdgeInsets.zero});

  /// Lo spazio intorno, solo quando la card si vede.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(appUpdateProvider).value;
    if (update == null) return const SizedBox.shrink();
    final p = context.pal;
    return Padding(
      padding: padding,
      child: AppCard(
        important: true,
        onTap: () async {
          final messenger = ScaffoldMessenger.of(context);
          final ok = await launchUrl(
            testApkUrl,
            mode: LaunchMode.externalApplication,
          ).catchError((_) => false);
          if (!ok) {
            messenger.showSnackBar(
              const SnackBar(
                content: Text('Non riesco ad aprire il browser. Riprova.'),
              ),
            );
          }
        },
        child: Row(
          children: [
            Icon(Icons.system_update_rounded, size: 34, color: p.accentText),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'C\'è una versione nuova',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Tocca per scaricarla e installala sopra questa: non perdi '
                    'niente.',
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                  ),
                ],
              ),
            ),
            Icon(Icons.download_rounded, color: p.accentText),
          ],
        ),
      ),
    );
  }
}
