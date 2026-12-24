import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../local_flags.dart';

/// Parametri Firebase passati con `--dart-define-from-file=env/prod.json`.
/// Se mancano, le notifiche push sono semplicemente disattivate.
class FirebaseConfig {
  static const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const _androidKey = String.fromEnvironment('FIREBASE_API_KEY_ANDROID');
  static const _androidApp = String.fromEnvironment('FIREBASE_APP_ID_ANDROID');
  static const _iosKey = String.fromEnvironment('FIREBASE_API_KEY_IOS');
  static const _iosApp = String.fromEnvironment('FIREBASE_APP_ID_IOS');

  static FirebaseOptions? get current {
    if (kIsWeb || projectId.isEmpty || senderId.isEmpty) return null;
    final (key, app) = switch (defaultTargetPlatform) {
      TargetPlatform.android => (_androidKey, _androidApp),
      TargetPlatform.iOS => (_iosKey, _iosApp),
      // Mac compreso: niente push per ora (servono APNs e l'account sviluppatore
      // Apple). Firebase non parte e il permesso delle notifiche non viene chiesto.
      _ => ('', ''),
    };
    if (key.isEmpty || app.isEmpty) return null;
    return FirebaseOptions(
      apiKey: key,
      appId: app,
      messagingSenderId: senderId,
      projectId: projectId,
      iosBundleId: 'com.milanacproclub.milanac',
    );
  }
}

/// Argomento FCM a cui sono iscritti tutti i membri approvati del club.
const clubTopic = 'milanac';

/// Le chiamate a FCM per iscriversi e uscire (nei test si sostituiscono). Il permesso delle
/// notifiche non si chiede qui: lo fa PhoneNotifications, al momento giusto e spiegando a
/// cosa serve. Il token c'è anche senza, così appena arriva il permesso suona tutto.
abstract class PushClient {
  Future<String?> getToken();
  Stream<String> get onTokenRefresh;
  Future<void> subscribeToTopic(String topic);
  Future<void> unsubscribeFromTopic(String topic);
  Future<void> deleteToken();
}

class _FirebasePushClient implements PushClient {
  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  @override
  Future<String?> getToken() => _fcm.getToken();
  @override
  Stream<String> get onTokenRefresh => _fcm.onTokenRefresh;
  @override
  Future<void> subscribeToTopic(String topic) => _fcm.subscribeToTopic(topic);
  @override
  Future<void> unsubscribeFromTopic(String topic) =>
      _fcm.unsubscribeFromTopic(topic);
  @override
  Future<void> deleteToken() => _fcm.deleteToken();
}

/// Notifiche push tramite Firebase Cloud Messaging (gratuito).
///
/// I messaggi sono inviati per argomento (topic) dai job di GitHub Actions:
/// nuovo Title Update, nuovo evento in calendario, promemoria presenze.
class PushService {
  PushService._() : _client = _FirebasePushClient(), _flags = openLocalFlags();

  /// Servizio già pronto, con un [PushClient] finto (test).
  @visibleForTesting
  PushService.test(this._client, {LocalFlags? flags})
    : _flags = flags ?? MemoryFlags() {
    _ready = true;
  }

  static final instance = PushService._();

  final PushClient _client;
  final LocalFlags _flags;
  bool _ready = false;

  /// Il token di questo telefono che il server ha già, scritto sul telefono.
  static const savedTokenKey = 'notifiche_token_salvato';
  String _savedToken = '';

  /// true se le notifiche del server arrivano davvero su questo telefono: Firebase è
  /// configurato e il server ha il suo token. Solo allora i promemoria programmati sul
  /// telefono non servono: senza i servizi di Google, o su un iPhone con l'app non firmata,
  /// il token non arriva e restano loro. Aprire l'app senza rete non li riaccende: il
  /// server il token ce l'ha già.
  final serverPushActive = ValueNotifier(false);

  Future<void> _setSavedToken(String token) async {
    _savedToken = token;
    serverPushActive.value = token.isNotEmpty;
    await _flags.setString(savedTokenKey, token);
  }

  /// Dà il token al server. Uno nuovo vale solo da quando il server ce l'ha: il vecchio
  /// non suona più.
  Future<void> _giveToken(
    String token,
    Future<void> Function(String token) save,
  ) async {
    if (token != _savedToken) await _setSavedToken('');
    await _limited(save(token));
    await _setSavedToken(token);
  }

  bool _subscribed = false;

  /// Chi apre le sezioni (il router).
  void Function(String route)? onOpenRoute;

  /// La sezione della notifica che ha aperto l'app, finché il router non la prende.
  String? _launchRoute;

  /// La sezione della notifica che ha aperto l'app; una volta sola.
  String? takeLaunchRoute() {
    final route = _launchRoute;
    _launchRoute = null;
    return route;
  }

  /// Con l'app aperta: false per non mostrare l'avviso (es. messaggio del canale già aperto).
  bool Function(Map<String, dynamic> data)? shouldShowInApp;

  StreamSubscription<String>? _tokenRefresh;

  /// Chiamato all'avvio: inizializza Firebase se configurato.
  Future<void> init() async {
    final options = FirebaseConfig.current;
    if (options == null) return;
    try {
      await Firebase.initializeApp(options: options);
      _ready = true;
      _savedToken = await _flags.getString(savedTokenKey) ?? '';
      serverPushActive.value = _savedToken.isNotEmpty;

      // Notifica toccata con l'app in background o chiusa → apri la sezione indicata.
      FirebaseMessaging.onMessageOpenedApp.listen(_open);
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _open(initial);

      // Con l'app aperta il sistema non mostra la notifica: la mostriamo noi.
      FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        if (n == null) return;
        showInApp(title: n.title, body: n.body, data: m.data);
      });

      // Token rimasto da cancellare (uscita senza rete): si riprova anche al ritorno
      // in primo piano.
      _lifecycle = AppLifecycleListener(
        onResume: () => unawaited(retryTokenCleanup()),
      );
    } catch (e) {
      debugPrint('Notifiche push non disponibili: $e');
    }
  }

  AppLifecycleListener? _lifecycle;

  /// Notifica arrivata con l'app aperta: avviso in basso, con "Apri" se porta a una
  /// sezione (`data['route']`). Vale per i telefoni (FCM) e per il browser (Web Push).
  void showInApp({
    String? title,
    String? body,
    Map<String, dynamic> data = const {},
  }) {
    if (shouldShowInApp != null && !shouldShowInApp!(data)) return;
    if (_alreadyShown(data['message'] ?? '$title\n$body')) return;
    final route = data['route'];
    messengerKey.currentState?.showSnackBar(
      SnackBar(
        // Con "Apri" resterebbe finché non lo si tocca, e fermerebbe i messaggi dopo.
        persist: false,
        duration: const Duration(seconds: 6),
        content: Text(
          [
            title,
            body,
          ].whereType<String>().where((t) => t.isNotEmpty).join('\n'),
        ),
        action: route == null
            ? null
            : SnackBarAction(label: 'Apri', onPressed: () => openRoute(route)),
      ),
    );
  }

  /// Lo stesso messaggio può arrivare per due strade (tempo reale della chat e
  /// notifica push con l'app aperta): entro mezzo minuto si avvisa una volta sola.
  final _shown = <Object, DateTime>{};
  static const _sameAlertWindow = Duration(seconds: 30);

  bool _alreadyShown(Object key) {
    final now = DateTime.now();
    _shown.removeWhere((_, at) => now.difference(at) > _sameAlertWindow);
    if (_shown.containsKey(key)) return true;
    _shown[key] = now;
    return false;
  }

  void _open(RemoteMessage m) => openRoute(m.data['route']);

  /// Apre la sezione di una notifica toccata (subito, o appena l'app è pronta).
  void openRoute(Object? route) {
    if (route is! String || !route.startsWith('/')) return;
    final open = onOpenRoute;
    if (open == null) {
      _launchRoute = route;
    } else {
      open(route);
    }
  }

  /// Iscrizioni e uscite una alla volta, nell'ordine in cui arrivano (l'uscita di un
  /// account finisce prima che il successivo si iscriva).
  Future<void> _queue = Future.value();

  Future<void> _serial(Future<void> Function() op) =>
      _queue = _queue.then((_) => op()).catchError((Object e) {
        debugPrint('Notifiche: $e');
      });

  /// Senza rete le chiamate a FCM possono restare in sospeso (le iscrizioni ai topic
  /// aspettano la connessione): oltre qualche secondo si va avanti, così un'uscita
  /// dall'account non resta bloccata dietro un'iscrizione.
  static Future<T> _limited<T>(Future<T> call) =>
      call.timeout(const Duration(seconds: 5));

  /// true quando il token di questo telefono è stato cancellato e nessuno si è più
  /// iscritto: un'altra uscita non ha niente da togliere.
  bool _tokenDeleted = false;

  /// Uscita senza rete: il token non si è potuto cancellare e le notifiche personali
  /// dell'account uscito arriverebbero ancora qui. Si riprova ogni minuto e al ritorno
  /// in primo piano, finché riesce o un altro account si iscrive (all'avvio ci pensa
  /// già l'uscita che parte senza nessuno collegato).
  bool _cleanupPending = false;
  Timer? _cleanupTimer;

  /// Ogni quanto si riprova a cancellare il token rimasto (senza rete).
  static const cleanupRetry = Duration(minutes: 1);

  /// Iscrive il dispositivo alle notifiche del club (solo membri approvati).
  /// [onToken] salva il token del telefono per le notifiche personali (formazione, chat).
  /// Risulta iscritto solo a token salvato: se qualcosa non riesce (rete, server) si
  /// riprova alla chiamata successiva.
  Future<void> subscribe({Future<void> Function(String token)? onToken}) {
    if (!_ready) return Future.value();
    return _serial(() async {
      if (_subscribed) return;
      _tokenDeleted = false;
      try {
        if (onToken != null) {
          // Prima l'ascolto dei rinnovi, poi il token: un rinnovo nel mezzo non si perde.
          await _tokenRefresh?.cancel();
          _tokenRefresh = _client.onTokenRefresh.listen((token) async {
            try {
              await _giveToken(token, onToken);
            } catch (e) {
              debugPrint('Token delle notifiche non salvato: $e');
            }
          });
          final token = await _limited(_client.getToken());
          if (token == null) return;
          await _giveToken(token, onToken);
          // Il token (anche uno rimasto da un'uscita senza rete) ora è dell'account che
          // entra: la sua riga passa a lui, a quello uscito non arriva più niente.
          _cleanupPending = false;
          _cleanupTimer?.cancel();
        }
        await _limited(_client.subscribeToTopic(clubTopic));
        _subscribed = true;
      } catch (e) {
        debugPrint('Iscrizione alle notifiche non riuscita: $e');
      }
    });
  }

  /// All'uscita dall'account il dispositivo smette di ricevere le notifiche del club e
  /// quelle personali dell'account appena uscito. Ogni passo per conto suo: senza rete
  /// uno non riesce, gli altri sì.
  Future<void> unsubscribe({
    Future<void> Function(String token)? onRemoveToken,
  }) {
    if (!_ready) return Future.value();
    return _serial(() async {
      if (_tokenDeleted && !_subscribed) return;
      await _tokenRefresh?.cancel();
      _tokenRefresh = null;
      try {
        final token = await _limited(_client.getToken());
        if (token != null && onRemoveToken != null) {
          await _limited(onRemoveToken(token));
        }
      } catch (e) {
        debugPrint('Token delle notifiche non tolto dal server: $e');
      }
      // FCM tiene in coda l'uscita dall'argomento finché non torna la rete: non si
      // aspetta, così senza rete l'uscita dall'account non resta ferma qui.
      unawaited(
        _client.unsubscribeFromTopic(clubTopic).catchError((Object e) {
          debugPrint('Uscita dalle notifiche del club non riuscita: $e');
        }),
      );
      _subscribed = false;
      await _setSavedToken('');
      // Il token si butta comunque: se la riga non si è potuta cancellare (sessione già
      // scaduta, rete assente) FCM risponde UNREGISTERED e la funzione notify la
      // cancella, così le notifiche personali di chi è uscito non arrivano più qui. Il
      // prossimo account si iscrive con un token nuovo.
      await _deleteToken();
    });
  }

  /// Cancella il token di questo telefono; se non riesce (rete) riprova più tardi.
  Future<void> _deleteToken() async {
    _cleanupTimer?.cancel();
    try {
      await _limited(_client.deleteToken());
      _tokenDeleted = true;
      _cleanupPending = false;
    } catch (e) {
      debugPrint('Token delle notifiche non cancellato: $e');
      _cleanupPending = true;
      _cleanupTimer = Timer(cleanupRetry, () => unawaited(retryTokenCleanup()));
    }
  }

  /// Riprova la cancellazione del token rimasta in sospeso; mai mentre un account è
  /// iscritto.
  Future<void> retryTokenCleanup() {
    if (!_ready) return Future.value();
    return _serial(() async {
      if (_subscribed || !_cleanupPending) return;
      await _deleteToken();
    });
  }

  /// true finché il token di un'uscita senza rete resta da cancellare.
  @visibleForTesting
  bool get tokenCleanupPending => _cleanupPending;

  /// Ferma i nuovi tentativi in sospeso (test).
  @visibleForTesting
  void dispose() {
    _cleanupTimer?.cancel();
    _lifecycle?.dispose();
    unawaited(_tokenRefresh?.cancel());
  }
}

/// [PushService.serverPushActive], per chi si ridisegna quando cambia.
final serverPushActiveProvider = Provider<bool>((ref) {
  final active = PushService.instance.serverPushActive;
  active.addListener(ref.invalidateSelf);
  ref.onDispose(() => active.removeListener(ref.invalidateSelf));
  return active.value;
});

/// Usato per mostrare messaggi da qualunque punto dell'app.
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// Avviso in basso sulla pagina aperta, da qualunque punto dell'app (anche fuori dai
/// widget).
void showAppMessage(
  String text, {
  Duration duration = const Duration(seconds: 4),
}) {
  messengerKey.currentState?.showSnackBar(
    SnackBar(content: Text(text), duration: duration),
  );
}
