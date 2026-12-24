import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'push_service.dart';

/// Quello che copre la pagina del router [navigator]: un foglio, un avviso, una pagina aperta
/// sopra. null se non c'è niente.
Route<dynamic>? _above(NavigatorState? navigator) {
  Route<dynamic>? top;
  // La condizione vera subito: non chiude niente, serve solo a leggere la più alta.
  navigator?.popUntil((route) {
    top = route;
    return true;
  });
  return top?.settings is Page ? null : top;
}

/// Le pagine dell'app, da quella a tutto schermo alla scheda aperta: ognuna può avere
/// qualcosa sopra (i fogli aperti dentro una scheda stanno nella sua).
List<NavigatorState> _navigators(GoRouter router) {
  final delegate = router.routerDelegate;
  final last = delegate.currentConfiguration.matches.lastOrNull;
  return [
    ?delegate.navigatorKey.currentState,
    if (last is ShellRouteMatch) ?last.navigatorKey.currentState,
  ];
}

/// Se sopra la pagina aperta non c'è niente: solo allora si propone qualcosa.
bool nothingAbove(GoRouter router) =>
    _navigators(router).every((n) => _above(n) == null);

/// Apre la sezione [route] di una notifica toccata mentre l'app è aperta. Il router cambia la
/// pagina ma lascia dov'è quello che ci sta sopra, che la coprirebbe: prima si chiude, una
/// cosa alla volta, come con Indietro. Un foglio con qualcosa di non salvato (o la lavagna
/// che registra) chiede conferma: chi sceglie di restare resta. Quello che non si può
/// chiudere (l'invio di un replay, una foto in salvataggio) resta, con un avviso per aprirla
/// dopo.
Future<void> openFromNotification(GoRouter router, String route) async {
  Future<bool> clear() async {
    for (final navigator in _navigators(router)) {
      if (!await _clear(router, navigator, route)) return false;
    }
    return true;
  }

  if (!await clear()) return;
  router.go(route);
  // Nella scheda che si apre può essere rimasto un foglio di prima. Si chiude subito, prima
  // che la pagina si disegni: quello che apre lei (la stanza vocale) deve restare.
  await clear();
}

/// Chiude quello che sta sopra la pagina di [navigator]. false se qualcosa è rimasto.
Future<bool> _clear(
  GoRouter router,
  NavigatorState navigator,
  String route,
) async {
  while (navigator.mounted) {
    final top = _above(navigator);
    if (top == null) return true;
    final root = router.routerDelegate.navigatorKey.currentState;
    final before = _above(root);
    await navigator.maybePop();
    if (!top.isActive) continue;
    final question = _above(root);
    if (question == null || question == before) {
      messengerKey.currentState?.showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 10),
          content: const Text('Finisci qui, poi apri la notifica.'),
          action: SnackBarAction(
            label: 'Apri',
            onPressed: () => PushService.instance.openRoute(route),
          ),
        ),
      );
      return false;
    }
    // "Uscire senza salvare?": si aspetta la risposta, e che la pagina si chiuda.
    await question.popped;
    await WidgetsBinding.instance.endOfFrame;
    if (top.isActive) return false;
  }
  return true;
}
