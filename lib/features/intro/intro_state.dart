import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/local_flags.dart';

/// true quando l'intro è terminata (o saltata).
final introDoneProvider = NotifierProvider<IntroDone, bool>(IntroDone.new);

class IntroDone extends Notifier<bool> {
  @override
  bool build() => false;

  void complete() => state = true;
}

/// L'app è stata aperta da una notifica (o da un link a una sezione): niente intro e
/// niente fogli di benvenuto, si va dritti lì.
final openedFromLinkProvider = NotifierProvider<OpenedFromLink, bool>(
  OpenedFromLink.new,
);

class OpenedFromLink extends Notifier<bool> {
  @override
  bool build() => false;

  void mark() => state = true;
}

/// Ogni quanto si vede l'intro all'apertura: si sceglie in Impostazioni, di serie sempre.
enum IntroFrequency {
  sempre('Sempre'),
  giorno('Una volta al giorno'),
  mai('Mai');

  const IntroFrequency(this.label);
  final String label;
}

final introFrequencyProvider =
    AsyncNotifierProvider<IntroFrequencyNotifier, IntroFrequency>(
      IntroFrequencyNotifier.new,
    );

class IntroFrequencyNotifier extends AsyncNotifier<IntroFrequency> {
  static const _key = 'intro_frequenza';

  /// Il giorno (italiano) dell'ultima intro vista.
  static const _seenKey = 'intro_vista';

  @override
  Future<IntroFrequency> build() async {
    try {
      final saved = await ref.read(localFlagsProvider).getString(_key);
      return IntroFrequency.values.asNameMap()[saved] ?? IntroFrequency.sempre;
    } catch (_) {
      return IntroFrequency.sempre;
    }
  }

  Future<void> set(IntroFrequency frequency) async {
    state = AsyncData(frequency);
    await ref.read(localFlagsProvider).setString(_key, frequency.name);
  }

  String get _today =>
      italianDay(ref.read(clockProvider)()).toIso8601String().substring(0, 10);

  /// L'intro si vede a questa apertura?
  Future<bool> due() async {
    final frequency = await future;
    if (frequency != IntroFrequency.giorno) {
      return frequency == IntroFrequency.sempre;
    }
    try {
      return await ref.read(localFlagsProvider).getString(_seenKey) != _today;
    } catch (_) {
      return true;
    }
  }

  /// L'intro è partita: per oggi è vista, anche se poi la si salta.
  Future<void> markSeen() async {
    try {
      await ref.read(localFlagsProvider).setString(_seenKey, _today);
    } catch (_) {
      // Non salvato: al massimo la si rivede.
    }
  }
}
