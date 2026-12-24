import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../features/calendario/club_event.dart';
import '../../features/presenze/evening.dart';
import '../errors.dart';
import '../teams.dart';
import 'push_service.dart';

/// La chiamata in lobby pronta per il gruppo del club: raggiunge anche chi ha l'app chiusa e
/// un telefono a cui il server non può mandare notifiche.
String lobbyCallText(ClubEvent e) {
  final opponent = matchHeadline(e, e.team ?? Team.milanac).opponent;
  final time = DateFormat('HH:mm').format(e.startsAt);
  return [
    'Tutti in lobby!',
    opponent == null
        ? '${e.title}, ore $time.'
        : 'Contro $opponent, ore $time.',
    if (e.partyCode case final code?) 'Party: $code',
  ].join('\n');
}

/// Dopo "Chiama": la conferma, con il messaggio pronto da mandare anche nel gruppo.
SnackBar lobbyCalledBar(ClubEvent e) => SnackBar(
  persist: false,
  duration: const Duration(seconds: 10),
  // Sulla stessa riga dove ci sta, sotto sui telefoni stretti.
  actionOverflowThreshold: .5,
  content: const Text('Squadra chiamata in lobby.'),
  action: SnackBarAction(
    label: 'Manda nel gruppo',
    onPressed: () async {
      try {
        await SharePlus.instance.share(ShareParams(text: lobbyCallText(e)));
      } catch (error) {
        showAppMessage(
          friendlyError(error, action: 'Condivisione non riuscita'),
        );
      }
    },
  ),
);
