import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config.dart';
import 'italian_time.dart';

/// L'ora corrente (un istante): nei test si sostituisce con un orario fisso
/// (le presenze cambiano comportamento alle 18:30). Per "oggi", la scadenza delle
/// risposte e gli orari mostrati si passa all'ora italiana (vedi italian_time.dart).
///
/// Chi la segue (`ref.watch(clockProvider)()`) si ridisegna da solo quando la risposta può
/// cambiare: al ritorno in primo piano, alle 18:30 e a mezzanotte italiane.
final clockProvider = Provider<DateTime Function()>((ref) {
  // Demo e test: ora ferma o decisa da chi prova, nessun timer in sospeso.
  if (!AppConfig.isDemo) {
    final timer = Timer(untilNextTurn(DateTime.now()), ref.invalidateSelf);
    final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
    ref.onDispose(timer.cancel);
    ref.onDispose(lifecycle.dispose);
  }
  // Una funzione nuova ogni volta (non `DateTime.now`): è così che chi la segue si accorge
  // del cambio.
  return () => DateTime.now();
});

/// Quanto manca alle prossime 18:30 o alla prossima mezzanotte in Italia, con un secondo in
/// più per essere già dall'altra parte.
Duration untilNextTurn(DateTime now) {
  final italy = italianClock(now);
  final deadline = DateTime.utc(italy.year, italy.month, italy.day, 18, 30);
  final next = italy.isBefore(deadline)
      ? deadline
      : DateTime.utc(italy.year, italy.month, italy.day + 1);
  return fromItalianClock(next).difference(now) + const Duration(seconds: 1);
}
