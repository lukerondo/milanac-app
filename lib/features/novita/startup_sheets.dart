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
import 'whats_new.dart';

/// I fogli all'avvio partono? Spenti in demo e nei test, che li accendono quando servono.
final startupSheetsEnabledProvider = Provider<bool>((ref) => !AppConfig.isDemo);

/// L'ultima versione di cui si sono viste le novità su questo telefono.
const _newsKey = 'novita_vista';

/// Il foglio che si apre da solo quando si entra nell'app, al massimo uno per apertura: le
/// novità dopo un aggiornamento, poi la domanda sulla musica del club. Sta attorno alle
/// schede, quindi mai sopra l'intro; mai se si è arrivati da una notifica, e mai il giorno in
/// cui si entra nel club, che è della propria carta.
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
    final flags = ref.read(localFlagsProvider);
    // Letto subito, prima che il walkout di benvenuto lo segni: se manca, su questo telefono
    // è la prima volta, e per chi comincia adesso niente è "nuovo".
    final known = await flags.getString(walkoutKey(me.id)) != null;
    if (!mounted) return;
    final news = await ref.read(whatsNewProvider.future);
    if (!known) return flags.setString(_newsKey, news.version);
    final seen = await flags.getString(_newsKey) == news.version;
    if (!mounted || ref.read(openedFromLinkProvider)) return;
    // Un walkout, un dialogo o un'altra pagina aperta sopra: si aspetta che si chiuda.
    do {
      await Future<void>.delayed(StartupSheets.delay);
      if (!mounted) return;
    } while (!(ModalRoute.of(context)?.isCurrent ?? false));
    if (!seen) {
      await showWhatsNew(context, news);
      await flags.setString(_newsKey, news.version);
    } else if (ref.read(soundtrackProvider).toAsk) {
      await offerClubTrack(context, ref);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
