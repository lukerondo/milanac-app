import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/push/push_service.dart' show showAppMessage;
import '../../core/theme.dart';
import '../../shared/scene.dart';
import '../../shared/scene_sheet.dart';
import 'soundtrack.dart';

/// "Vuoi la musica del club?": si chiede una volta sola ([SoundtrackState.toAsk]), perché
/// sono 22 MB. Chi chiude senza rispondere ha detto no: la ritrova nel Club.
Future<void> offerClubTrack(BuildContext context, WidgetRef ref) async {
  final soundtrack = ref.read(soundtrackProvider.notifier);
  final yes = await showSceneSheet<bool>(
    context,
    builder: (_) => const _Offer(),
  );
  if (yes ?? false) {
    showAppMessage(
      'La sto scaricando. Poi si accende e si spegne dall\'icona in alto.',
    );
    await soundtrack.useClubTrack(offered: true);
  } else {
    await soundtrack.removeTrack();
  }
}

class _Offer extends StatelessWidget {
  const _Offer();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SceneSheet(
      scene: Scene.musica,
      title: 'Vuoi la musica del club?',
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Sì, scaricala'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: const Text('No, grazie'),
        ),
      ],
      children: [
        Text(
          'Canzoni strumentali suonate da noi, in sottofondo mentre usi l\'app. '
          'Pesa 22 MB e si scarica una volta sola.',
          style: TextStyle(fontSize: 16, height: 1.35, color: p.text),
        ),
        const SizedBox(height: 10),
        Text(
          'Se stai già ascoltando altro, resta zitta. Se cambi idea la trovi nel '
          'Club, in Colonna sonora.',
          style: TextStyle(fontSize: 15, height: 1.35, color: p.textMuted),
        ),
      ],
    );
  }
}
