import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config.dart';

/// Com'è messo il telefono, chiesto prima di far sentire qualcosa da soli: [busy] sta già
/// suonando altro (musica, podcast), [silenced] ha la suoneria spenta o in vibrazione (su
/// iPhone non si può sapere).
typedef PhoneAudio = ({bool busy, bool silenced});

const _free = (busy: false, silenced: false);

/// La domanda al telefono. Va fatta quando l'app non sta suonando niente: su Android conta
/// anche il suono dell'app stessa.
final phoneAudioProvider = Provider<Future<PhoneAudio> Function()>(
  (ref) => AppConfig.isDemo || kIsWeb ? () async => _free : _ask,
);

/// La risposta all'avvio, una sola per l'intro e per la musica: chiederla di nuovo dopo che il
/// video è partito direbbe "suona già qualcosa", cioè il video.
final launchAudioProvider = Provider<Future<PhoneAudio>>(
  (ref) => ref.read(phoneAudioProvider)(),
);

Future<PhoneAudio> _ask() async {
  try {
    return await _read().timeout(const Duration(seconds: 1));
  } catch (_) {
    // Il telefono non risponde: l'app fa come se fosse libero.
    return _free;
  }
}

Future<PhoneAudio> _read() async {
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      final audio = AndroidAudioManager();
      return (
        busy: await audio.isMusicActive(),
        silenced: await audio.getRingerMode() != AndroidRingerMode.normal,
      );
    case TargetPlatform.iOS:
      return (
        busy: await AVAudioSession().isOtherAudioPlaying,
        silenced: false,
      );
    default:
      return _free;
  }
}
