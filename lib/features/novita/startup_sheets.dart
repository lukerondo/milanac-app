import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/providers.dart';
import '../../core/config.dart';
import '../../core/local_flags.dart';
import '../intro/intro_state.dart';
import '../musica/soundtrack.dart';
import '../musica/soundtrack_offer.dart';
import '../walkout/celebrations.dart';

/// I fogli all'avvio partono? Spenti in demo e nei test, che li accendono quando servono.
final startupSheetsEnabledProvider = Provider<bool>((ref) => !AppConfig.isDemo);

/// Il foglio che si apre da solo quando si entra nell'app, al massimo uno per apertura.
/// Sta attorno alle schede, quindi mai sopra l'intro; mai se si è arrivati da una notifica,
/// e mai il giorno in cui si entra nel club, che è della propria carta.
class StartupSheets extends ConsumerStatefulWidget {
  const StartupSheets({super.key, required this.child});
  final Widget child;

  /// Prima si vede la Home, e parte l'eventuale walkout.
  static const delay = Duration(seconds: 2);

  @override
  ConsumerState<StartupSheets> createState() => _StartupSheetsState();
}

class _StartupSheetsState extends ConsumerState<StartupSheets> {
  @override
  void initState() {
    super.initState();
    if (ref.read(startupSheetsEnabledProvider)) unawaited(_open());
  }

  Future<void> _open() async {
    final me =
        ref.read(profileProvider).value ??
        await ref.read(profileProvider.future);
    if (me == null || !mounted) return;
    // Letto subito, prima che il walkout di benvenuto lo segni: se manca, su questo telefono
    // è la prima volta.
    final known =
        await ref.read(localFlagsProvider).getString(walkoutKey(me.id)) != null;
    if (!known || !mounted || ref.read(openedFromLinkProvider)) return;
    // Un walkout, un dialogo o un'altra pagina aperta sopra: si aspetta che si chiuda.
    do {
      await Future<void>.delayed(StartupSheets.delay);
      if (!mounted) return;
    } while (!(ModalRoute.of(context)?.isCurrent ?? false));
    if (ref.read(soundtrackProvider).toAsk) await offerClubTrack(context, ref);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
