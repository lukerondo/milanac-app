import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio_focus.dart';
import '../../core/theme.dart';
import 'intro_page.dart';
import 'intro_state.dart';

/// "Intro del club" nelle Impostazioni: ogni quanto si vede quando si apre l'app, e
/// "Rivedi l'intro".
Future<void> showIntroSettings(BuildContext context, WidgetRef ref) async {
  final replay = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _IntroSheet(),
  );
  if (replay != true || !context.mounted) return;
  // La musica del club si ferma finché c'è l'intro, poi riprende da sola.
  final focus = ref.read(audioFocusProvider.notifier)..claim(AudioUse.intro);
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(builder: (_) => const IntroPage(replay: true)),
  );
  focus.release(AudioUse.intro);
}

class _IntroSheet extends ConsumerWidget {
  const _IntroSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'INTRO DEL CLUB',
                      style: TextStyle(
                        fontFamily: sportFont,
                        fontWeight: FontWeight.w600,
                        fontSize: 22,
                        letterSpacing: .5,
                        color: p.text,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Il video che vedi quando apri l\'app. Da una notifica si salta '
                    'sempre.',
                    style: TextStyle(color: p.textMuted, fontSize: 15),
                  ),
                ],
              ),
            ),
            RadioGroup<IntroFrequency>(
              groupValue: ref.watch(introFrequencyProvider).value,
              onChanged: (choice) {
                if (choice == null) return;
                ref.read(introFrequencyProvider.notifier).set(choice);
                Navigator.pop(context);
              },
              child: Column(
                children: [
                  for (final f in IntroFrequency.values)
                    RadioListTile<IntroFrequency>(
                      value: f,
                      title: Text(f.label),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: OutlinedButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Rivedi l\'intro'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
