import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/albo_doro/albo_doro_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/new_password_page.dart';
import '../features/auth/pending_page.dart';
import '../features/carte/carte_speciali_page.dart';
import '../features/chat/channel_page.dart';
import '../features/chat/chat_desktop.dart';
import '../features/club/club_page.dart';
import '../features/direttivo/direttivo_page.dart';
import '../features/formazione/formazione_page.dart';
import '../features/home/home_page.dart';
import '../features/impostazioni/impostazioni_page.dart';
import '../features/intro/intro_page.dart';
import '../features/intro/intro_state.dart';
import '../features/lavagna/board_page.dart';
import '../features/moderazione/reports_page.dart';
import '../features/mondo/mondo_page.dart';
import '../features/partite/partite_page.dart';
import '../features/musica/musica_page.dart';
import '../features/novita/startup_sheets.dart';
import '../features/presenze/presenze_page.dart';
import '../features/privacy/privacy_page.dart';
import '../features/profilo/profilo_page.dart';
import '../features/regolamento/regolamento_page.dart';
import '../features/regolamento/rules_accept_page.dart';
import '../features/regolamento/rules_editor_page.dart';
import '../features/regolamento/rules_repository.dart';
import '../features/registrazione/registration_page.dart';
import '../features/risultati/match_detail_page.dart';
import '../features/rosa/rosa_page.dart';
import '../features/tattiche/tattiche_page.dart';
import '../shared/app_shell.dart';
import '../shared/offline_page.dart';
import '../shared/sections.dart';
import '../shared/update_page.dart';
import '../shared/wide_layout.dart';
import 'app_version.dart';
import 'auth/profile.dart';
import 'auth/providers.dart';
import 'config.dart';
import 'push/open_route.dart';
import 'push/push_service.dart';

/// Pagine "di servizio" fuori dall'app: da lì, chi ha finito torna alla Home.
const gatePaths = {
  '/intro',
  '/login',
  '/attesa',
  '/offline',
  '/registrazione',
  '/regolamento/accetta',
  '/regolamento/scrivi',
  '/nuova-password',
};

/// Pagine che si leggono anche senza account (gli store chiedono di poterle aprire da un
/// indirizzo): nessuna porta, nemmeno l'intro.
const publicPaths = {'/privacy', '/termini'};

/// Vecchi indirizzi (notifiche già inviate, link salvati) → dove stanno adesso.
const _movedPaths = {
  '/calendario': '/partite?scheda=calendario',
  '/risultati': '/partite?scheda=risultati',
  '/tornei': '/partite?scheda=tornei',
  '/carta': '/profilo',
};

/// Sezione chiesta (da una notifica o da un link) mentre davanti c'era ancora una porta
/// ([gatePaths]: l'intro, l'accesso, il regolamento): si apre appena è passata. Se l'app si è
/// aperta toccando una notifica c'è già dal primo momento.
final pendingRouteProvider = NotifierProvider<PendingRoute, String?>(
  PendingRoute.new,
);

class PendingRoute extends Notifier<String?> {
  /// Il valore buono. Il router lo cambia anche mentre si costruisce la prima pagina (app
  /// aperta da un link), quando lo stato di un provider non si può toccare: quello segue
  /// subito dopo.
  String? _route;

  @override
  String? build() => _route = PushService.instance.takeLaunchRoute();

  void set(String? route) {
    _route = route;
    scheduleMicrotask(() {
      if (ref.mounted) state = _route;
    });
  }

  /// La sezione in sospeso, una volta sola. I vecchi indirizzi si traducono qui: a un redirect
  /// che ne chiama un altro il router risponde con la Home.
  String? take() {
    final route = _route;
    if (route == null) return null;
    set(null);
    return _movedPaths[Uri.parse(route).path] ?? route;
  }
}

/// Apre la sezione di una notifica toccata ad app aperta; davanti a una porta aspetta.
final notificationOpenerProvider = Provider<void Function(String route)>((ref) {
  final router = ref.watch(routerProvider);
  return (route) {
    final here = router.routerDelegate.currentConfiguration;
    if (here.isEmpty || gatePaths.contains(here.uri.path)) {
      ref.read(pendingRouteProvider.notifier).set(route);
    } else {
      unawaited(openFromNotification(router, route));
    }
  };
});

/// Fa ricalcolare i redirect al router quando cambiano intro, sessione, profilo,
/// recupero password o versione del regolamento.
class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    ref.listen(introDoneProvider, (_, _) => notifyListeners());
    ref.listen(sessionProvider, (_, _) => notifyListeners());
    ref.listen(profileProvider, (_, _) => notifyListeners());
    ref.listen(passwordRecoveryProvider, (_, _) => notifyListeners());
    ref.listen(latestRulesProvider, (_, _) => notifyListeners());
    ref.listen(rulesWriteLaterProvider, (_, _) => notifyListeners());
    ref.listen(
      updateRequiredProvider.select((v) => v.value ?? false),
      (_, _) => notifyListeners(),
    );
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);
  // La notifica che ha aperto l'app si legge qui, prima che parta l'intro.
  final pending = ref.read(pendingRouteProvider.notifier);

  return GoRouter(
    initialLocation: '/intro',
    refreshListenable: refresh,
    // Indirizzo che non esiste (scritto a mano nel browser, link vecchio): alla Home,
    // che poi rimanda dove serve (intro, accesso, ...).
    onException: (_, _, router) => router.go('/'),
    redirect: (context, state) {
      final moved = _movedPaths[state.uri.path];
      if (moved != null) return moved;
      final loc = state.matchedLocation;
      // Versione troppo vecchia per il club: prima di tutto, anche dell'intro e dell'accesso.
      if (ref.read(updateRequiredProvider).value ?? false) {
        return loc == '/aggiorna' ? null : '/aggiorna';
      }
      if (loc == '/aggiorna') return '/';
      if (!ref.read(introDoneProvider) && !publicPaths.contains(loc)) {
        // Una notifica aperta ad app chiusa: ricordiamo dove andare dopo l'intro.
        if (loc != '/intro' && !gatePaths.contains(loc)) {
          pending.set(state.uri.toString());
        }
        return loc == '/intro' ? null : '/intro';
      }

      // In demo non c'è login: intro e pagina di blocco rimandano alla Home;
      // accesso e registrazione restano visitabili per provarli.
      final target = AppConfig.isDemo
          ? (loc == '/intro' || loc == '/attesa' ? goHome : null)
          : gateRedirect(
              loc: loc,
              session: ref.read(sessionProvider).whenData((s) => s != null),
              passwordRecovery: ref.read(passwordRecoveryProvider),
              profile: ref.read(profileProvider),
              rules: ref.read(latestRulesProvider).whenData((r) => r?.number),
              rulesWriteLater: ref.read(rulesWriteLaterProvider),
            );
      // Passate le porte: alla sezione in sospeso, o alla Home.
      if (target == goHome) return pending.take() ?? '/';
      if (target == null && loc == '/') return pending.take();
      return target;
    },
    routes: [
      GoRoute(path: '/intro', builder: (_, _) => const IntroPage()),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/attesa', builder: (_, _) => const PendingPage()),
      GoRoute(
        path: '/registrazione',
        builder: (_, state) => RegistrationPage(
          initialStep:
              int.tryParse(state.uri.queryParameters['passo'] ?? '') ?? 1,
        ),
      ),
      GoRoute(
        path: '/regolamento/accetta',
        builder: (_, _) => const RulesAcceptPage(),
      ),
      GoRoute(
        path: '/regolamento/scrivi',
        builder: (_, _) => const RulesEditorPage(firstTime: true),
      ),
      GoRoute(path: '/aggiorna', builder: (_, _) => const UpdatePage()),
      GoRoute(
        path: '/nuova-password',
        builder: (_, _) => const NewPasswordPage(),
      ),
      GoRoute(path: '/offline', builder: (_, _) => const OfflinePage()),
      GoRoute(path: '/privacy', builder: (_, _) => const PrivacyPage()),
      GoRoute(path: '/termini', builder: (_, _) => const TermsPage()),
      // Profilo e impostazioni: a tutto schermo, sopra le schede.
      GoRoute(path: '/profilo', builder: (_, _) => const ProfiloPage()),
      GoRoute(
        path: '/impostazioni',
        builder: (_, state) => ImpostazioniPage(
          initialSection: state.uri.queryParameters['sezione'],
        ),
      ),
      // Conversazione (anche dalle notifiche): a schermo intero sui telefoni; sugli
      // schermi larghi sta accanto all'elenco dei canali e compare senza l'animazione
      // di una pagina nuova.
      GoRoute(
        path: '/chat/:slug',
        pageBuilder: (context, state) {
          final page = ChannelPage(
            slug: state.pathParameters['slug']!,
            openVoice: state.uri.queryParameters['stanza'] == '1',
            messageId: state.uri.queryParameters['messaggio'],
            jump: state.extra,
          );
          final name = state.name ?? state.path;
          final arguments = <String, String>{
            ...state.pathParameters,
            ...state.uri.queryParameters,
          };
          return isWideLayoutNow(context)
              ? NoTransitionPage<void>(
                  key: state.pageKey,
                  name: name,
                  arguments: arguments,
                  restorationId: state.pageKey.value,
                  child: page,
                )
              : MaterialPage<void>(
                  key: state.pageKey,
                  name: name,
                  arguments: arguments,
                  restorationId: state.pageKey.value,
                  child: page,
                );
        },
      ),
      // Lavagna tattica: nuova o uno schema salvato.
      GoRoute(path: '/lavagna', builder: (_, _) => const BoardPage()),
      GoRoute(
        path: '/lavagna/:id',
        builder: (_, state) =>
            SavedBoardPage(tacticId: state.pathParameters['id']!),
      ),
      // Le cinque schede della barra in basso: ognuna ricorda dove eri rimasto.
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => StartupSheets(child: MainShell(shell: shell)),
        branches: [
          StatefulShellBranch(routes: [_section('/', (_) => const HomePage())]),
          StatefulShellBranch(
            routes: [
              _section(
                '/presenze',
                (state) => PresenzePage(
                  initialDay: DateTime.tryParse(
                    state.uri.queryParameters['giorno'] ?? '',
                  ),
                  initialTab: state.uri.queryParameters['scheda'],
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              _section(
                '/partite',
                (state) =>
                    PartitePage(tab: state.uri.queryParameters['scheda']),
              ),
              // `?squadra=milanac|futuro`: la formazione di quella squadra (senza,
              // quella del giocatore).
              _section(
                '/formazione',
                (state) => FormazionePage(team: formationTeamOf(state.uri)),
                actions: const [FormationPdfAction()],
              ),
              // Partita (dalla lista dei risultati e dalla notifica del risultato).
              GoRoute(
                path: '/partita/:id',
                builder: (_, state) =>
                    MatchDetailPage(matchId: state.pathParameters['id']!),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              // L'elenco dei canali (su schermo largo, con la conversazione accanto).
              GoRoute(
                path: '/chat',
                pageBuilder: (_, state) =>
                    _fadePage(state, const ChatSection()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              _section('/club', (_) => const ClubPage()),
              _section(
                '/rosa',
                (_) => const RosaPage(),
                actions: const [RosaViewButton()],
                maxWidth: double.infinity,
              ),
              _section(
                '/carte-speciali',
                (_) => const CarteSpecialiPage(),
                maxWidth: double.infinity,
              ),
              _section('/tattiche', (_) => const TattichePage()),
              _section(
                '/mondo',
                (state) => MondoPage(tab: state.uri.queryParameters['scheda']),
              ),
              _section('/albo-doro', (_) => const AlboDoroPage()),
              _section('/regolamento', (_) => const RegolamentoPage()),
              _section('/musica', (_) => const MusicaPage()),
              _section('/direttivo', (_) => const DirettivoPage()),
              // Presenze di stasera per il Direttivo (anche dalle notifiche).
              GoRoute(
                path: '/direttivo/stasera',
                builder: (_, _) => const TonightAttendancePage(),
              ),
              // Rosa e squadre, con le richieste d'ingresso (dalle notifiche).
              GoRoute(
                path: '/direttivo/rosa',
                builder: (_, _) => const RosaManagementPage(),
              ),
              // Le segnalazioni dei membri (dal messaggio automatico e dalla notifica).
              GoRoute(
                path: '/direttivo/segnalazioni',
                builder: (_, _) => const ReportsPage(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

/// Una sezione dentro una scheda: barra in alto comune (con le azioni della pagina,
/// come nelle tavole) e passaggio in dissolvenza tra le pagine iniziali delle schede.
GoRoute _section(
  String path,
  Widget Function(GoRouterState state) page, {
  List<Widget> actions = const [],
  double maxWidth = ContentWidth.maxWidth,
}) => GoRoute(
  path: path,
  pageBuilder: (_, state) => _fadePage(
    state,
    SectionFrame(
      path: path,
      actions: actions,
      maxWidth: maxWidth,
      child: page(state),
    ),
  ),
);

/// Pagina di una scheda, che compare in dissolvenza.
Page<void> _fadePage(GoRouterState state, Widget child) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      transitionDuration: const Duration(milliseconds: 220),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      child: child,
    );

/// Risposta di [gateRedirect]: "torna alla Home (o alla sezione in sospeso)".
const goHome = '@home';

/// Le porte dell'app, in ordine: accesso, nuova password, profilo (o nessuna
/// connessione), registrazione, account attivo, regolamento, primo regolamento del
/// Direttivo, sezioni riservate. Restituisce dove andare, [goHome] o null (resta).
/// È una funzione pura: i test provano così anche la logica di produzione.
String? gateRedirect({
  required String loc,
  required AsyncValue<bool> session,
  required bool passwordRecovery,
  required AsyncValue<Profile?> profile,
  required AsyncValue<int?> rules,
  required bool rulesWriteLater,
}) {
  String? goTo(String target) => loc == target ? null : target;

  if (publicPaths.contains(loc)) return null;

  if (session.isLoading && !session.hasError) return null;
  if (!(session.value ?? false)) return goTo('/login');

  // Link "password dimenticata" appena aperto: prima la nuova password.
  if (passwordRecovery) return goTo('/nuova-password');

  // Profilo che non arriva (rete assente, server irraggiungibile): si aspetta sulla
  // pagina "Nessuna connessione", che riprova da sola. Non è un profilo mancante:
  // chi è già registrato non deve finire sulla registrazione.
  if (profile.hasError && !profile.hasValue) return goTo('/offline');
  if (profile.isLoading && !profile.hasError) return null;
  final p = profile.value;

  // 1) I tre passi della registrazione.
  if (p == null || !p.registrationCompleted) return goTo('/registrazione');
  // 2) Account rimosso o sospeso dal Direttivo.
  if (!p.active) return goTo('/attesa');
  // 3) Il regolamento, nella sua ultima versione. Chi non è ancora entrato nel club
  //    (ruolo "in attesa") deve accettarlo. Se il regolamento non si carica (rete) si
  //    va avanti con quello che si sa: la sua pagina gestisce errori e nuovi tentativi.
  if (rules.isLoading && !rules.hasError) return null;
  final latest = rules.value;
  // 3b) Regolamento accettato e richiesta fatta: si aspetta che il Direttivo accetti
  //     (pagina d'attesa, che si sblocca da sola). Con una versione nuova si rilegge prima.
  if (p.awaitingApproval &&
      (latest == null || p.rulesAcceptedVersion == latest)) {
    return goTo('/attesa');
  }
  if ((latest != null && p.rulesAcceptedVersion != latest) || !p.isApproved) {
    return goTo('/regolamento/accetta');
  }
  // 4) Nessuna versione pubblicata: il primo del Direttivo che entra la scrive (con
  //    "Più tardi" il promemoria resta nella Sala Direttivo, che riapre l'editor).
  final noRulesYet = rules.hasValue && latest == null;
  if (p.isDirettivo && noRulesYet && !rulesWriteLater) {
    return goTo('/regolamento/scrivi');
  }
  if (loc == '/regolamento/scrivi' && p.isDirettivo && noRulesYet) return null;

  // La Sala Direttivo (e le altre sezioni riservate) solo per il Direttivo.
  final reserved =
      appSections.any((s) => s.direttivoOnly && s.path == loc) ||
      loc.startsWith('/direttivo/');
  if (reserved && !p.isDirettivo) return '/';
  return gatePaths.contains(loc) ? goHome : null;
}
