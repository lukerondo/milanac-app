import 'package:flutter/material.dart';

import '../../core/teams.dart';
import '../formazione/formazione_page.dart' show formationPath;

/// Come si mostra un messaggio automatico del server (`meta.type`) e dove porta toccandolo.
/// Un tipo nuovo va aggiunto qui e in `SYSTEM_PUSHES` (supabase/functions/notify/index.ts);
/// le app vecchie lo mostrano come un messaggio automatico qualunque.
class SystemMessageKind {
  const SystemMessageKind(
    this.icon, {
    this.route,
    this.official = false,
    this.gold = false,
  });

  final IconData icon;

  /// La pagina che apre (null = nessuna). Dentro le schede: ci si va con `go`.
  final String Function(Map<String, dynamic> meta)? route;

  /// Arriva anche a chi ha spento gli avvisi della chat (non a chi silenzia il canale).
  final bool official;

  /// Fondo oro: riguarda la squadra intera.
  final bool gold;

  static SystemMessageKind of(String type) =>
      _all[type] ?? const SystemMessageKind(Icons.info_rounded);

  static final _all = <String, SystemMessageKind>{
    // La formazione della squadra del messaggio (se manca, quella del giocatore).
    'formation': SystemMessageKind(
      Icons.sports_soccer_rounded,
      route: (meta) => formationPath(Team.parse(meta['team'])),
      gold: true,
    ),
    'special_cards': SystemMessageKind(
      Icons.military_tech_rounded,
      route: (_) => '/carte-speciali',
      gold: true,
    ),
    'new_member': SystemMessageKind(
      Icons.person_add_alt_1_rounded,
      route: (_) => '/rosa',
      official: true,
    ),
    // Promemoria del lunedì e del mercoledì: dritti ai risultati.
    'results_reminder': SystemMessageKind(
      Icons.scoreboard_rounded,
      route: (_) => '/partite?scheda=risultati',
      official: true,
    ),
    // Richiesta d'ingresso: dove si accetta o si rifiuta.
    'join_request': SystemMessageKind(
      Icons.how_to_reg_rounded,
      route: (_) => '/direttivo/rosa',
      official: true,
    ),
    // Pausa del club, partita spostata o annullata: il calendario con i giorni.
    'club_break': SystemMessageKind(
      Icons.pause_circle_outline_rounded,
      route: (_) => '/partite',
      official: true,
    ),
    'event_moved': SystemMessageKind(
      Icons.event_repeat_rounded,
      route: (_) => '/partite',
      official: true,
    ),
    'event_cancelled': SystemMessageKind(
      Icons.event_busy_rounded,
      route: (_) => '/partite',
      official: true,
    ),
    // "Tutti in lobby": chi deve entrare riceve già la sua notifica personale.
    'lobby_call': SystemMessageKind(
      Icons.campaign_rounded,
      route: (_) => '/',
      gold: true,
    ),
    // Sala Direttivo: chi non viene più dopo le 18:30 e le segnalazioni dei membri.
    'late_change': SystemMessageKind(
      Icons.person_off_rounded,
      route: (_) => '/presenze',
      official: true,
    ),
    'report': SystemMessageKind(
      Icons.flag_rounded,
      route: (_) => '/direttivo/segnalazioni',
      official: true,
    ),
  };
}
