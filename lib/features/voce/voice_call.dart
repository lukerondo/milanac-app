import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import '../../core/audio_focus.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/push/push_service.dart' show messengerKey;
import '../chat/chat_repository.dart';
import 'voice_engine.dart';
import 'voice_foreground.dart';
import 'voice_models.dart';
import 'voice_nudge.dart';
import 'voice_repository.dart';

enum VoicePhase { idle, connecting, inRoom, error }

/// Lo stato della propria presenza nella stanza vocale (una sola alla volta,
/// resta attiva anche cambiando pagina).
class VoiceCallState {
  const VoiceCallState({
    this.phase = VoicePhase.idle,
    this.channel,
    this.roomId,
    this.sessionId,
    this.muted = false,
    this.speakerphone = true,
    this.speaking = const {},
    this.error,
    this.since,
    this.leavingAt,
    this.leavingWhy,
  });

  final VoicePhase phase;
  final Channel? channel;
  final String? roomId;
  final String? sessionId;

  /// Il muto scelto dall'utente (mentre registra un vocale il motore è in muto
  /// comunque, ma qui resta la sua scelta).
  final bool muted;
  final bool speakerphone;

  /// Numeri utente Agora di chi sta parlando adesso.
  final Set<int> speaking;
  final String? error;
  final DateTime? since;

  /// Quando il server ci farà uscire se non si parla e non si tocca "Sono qui"
  /// (null: nessuna scadenza vicina), e perché: `idle` (silenzio) o `alone` (soli).
  final DateTime? leavingAt;
  final String? leavingWhy;

  bool get isActive =>
      phase == VoicePhase.connecting || phase == VoicePhase.inRoom;

  bool isIn(String channelId) => isActive && channel?.id == channelId;

  VoiceCallState copyWith({
    VoicePhase? phase,
    String? roomId,
    String? sessionId,
    bool? muted,
    bool? speakerphone,
    Set<int>? speaking,
    DateTime? since,
  }) => VoiceCallState(
    phase: phase ?? this.phase,
    channel: channel,
    roomId: roomId ?? this.roomId,
    sessionId: sessionId ?? this.sessionId,
    muted: muted ?? this.muted,
    speakerphone: speakerphone ?? this.speakerphone,
    speaking: speaking ?? this.speaking,
    error: error,
    since: since ?? this.since,
    leavingAt: leavingAt,
    leavingWhy: leavingWhy,
  );

  /// Lo stesso stato con l'avviso di uscita messo o tolto ([at] null).
  VoiceCallState withLeaving(DateTime? at, [String? why]) => VoiceCallState(
    phase: phase,
    channel: channel,
    roomId: roomId,
    sessionId: sessionId,
    muted: muted,
    speakerphone: speakerphone,
    speaking: speaking,
    error: error,
    since: since,
    leavingAt: at,
    leavingWhy: at == null ? null : why,
  );
}

class VoiceCall extends Notifier<VoiceCallState> {
  VoiceEngine? _engine;
  Timer? _heartbeat;
  StreamSubscription<Set<int>>? _speakSub;
  StreamSubscription<VoiceException>? _failSub;

  /// Le stanze aperte, seguite direttamente dalla chiamata (non da un provider, che
  /// Riverpod mette in pausa quando la chat non si vede): se la propria sparisce
  /// (chiusa dal Direttivo per tutti) si chiede subito al server se si è ancora
  /// dentro, senza aspettare il segno di vita del minuto. Solo la sua risposta fa
  /// uscire (un elenco momentaneamente senza la stanza no).
  StreamSubscription<List<VoiceRoom>>? _roomsSub;
  _OnResume? _onResume;
  late VoiceForeground _foreground;
  var _foregroundOn = false;

  /// Numero dell'ingresso in corso: [leave] e ogni nuovo [enter] lo cambiano. Un
  /// ingresso ancora in connessione, al passo successivo, vede di essere superato
  /// e chiude da sé quello che ha aperto (sessione e motore).
  var _attempt = 0;

  /// Finisce quando l'ultimo ingresso (o uscita) ha chiuso i conti con il server:
  /// chi viene dopo lo aspetta, così uscite e ingressi arrivano in ordine.
  Future<void> _settled = Future.value();

  /// Segni di vita periodici falliti di fila (rete assente).
  var _missedBeats = 0;

  /// Dopo quanti segni di vita falliti di fila si esce: tre minuti senza server.
  static const _maxMissedBeats = 9;

  /// Si è toccato "Sono qui" e il server non lo sa ancora.
  var _confirm = false;

  /// Si è parlato e il server non lo sa ancora (un segno di vita non è arrivato).
  var _spoke = false;

  /// Alla scadenza dell'avviso si chiede subito al server com'è finita.
  Timer? _deadline;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _warnBar;
  late VoiceNudge _nudge;

  /// Si sta registrando un vocale o un replay: il motore è in muto.
  var _recording = false;

  @override
  VoiceCallState build() {
    _foreground = ref.read(voiceForegroundProvider);
    _nudge = ref.read(voiceNudgeProvider);
    _recording = _isRecording(ref.read(audioFocusProvider));
    ref.listen(audioFocusProvider, (_, uses) {
      final recording = _isRecording(uses);
      if (recording == _recording) return;
      _recording = recording;
      _applyMute();
    });
    // Cambio di account (anche senza logout: account eliminato, sessione scaduta):
    // fuori dalla stanza, dopo il giro in corso (può capitare mentre si disegna).
    ref.listen(currentUserIdProvider, (previous, next) {
      if (previous != next) scheduleMicrotask(_leaveIfActive);
    });
    ref.onDispose(() {
      _attempt++;
      _teardown();
    });
    return const VoiceCallState();
  }

  /// Entra nella stanza del canale (aprendola se non c'è); se si era in un'altra,
  /// prima ne esce. Finisce quando si è dentro (o l'ingresso non è riuscito).
  Future<void> enter(Channel channel) {
    if (state.isActive && state.channel?.id == channel.id) return _settled;
    final attempt = ++_attempt;
    final previous = _close();
    state = VoiceCallState(phase: VoicePhase.connecting, channel: channel);
    ref.read(audioFocusProvider.notifier).claim(AudioUse.chiamata);
    return _settled = _connect(channel, attempt, previous);
  }

  Future<void> _connect(
    Channel channel,
    int attempt,
    Future<void> previous,
  ) async {
    final repo = ref.read(voiceRepositoryProvider);
    final newEngine = ref.read(voiceEngineFactoryProvider);
    final userId = ref.read(currentUserIdProvider);
    final clock = ref.read(clockProvider);
    bool stale() => attempt != _attempt;
    // Quello che l'ingresso ha aperto e non ha ancora passato alla chiamata: se va
    // male, o se intanto si esce o si cambia stanza, si chiude qui in fondo.
    String? sessionId;
    VoiceEngine? engine;
    try {
      // Prima l'uscita dalla stanza di prima: il server la riceve prima dell'ingresso.
      await previous;
      if (stale()) return;
      if (userId == null) {
        throw const VoiceException('Accedi per entrare nella stanza.');
      }
      if (!await _microphoneAllowed()) {
        throw const VoiceException(
          kIsWeb
              ? 'Serve il permesso del microfono: consentilo dal lucchetto '
                    'accanto all\'indirizzo della pagina e riprova.'
              : 'Serve il permesso del microfono: attivalo nelle impostazioni '
                    'del telefono e riprova.',
        );
      }
      if (stale()) return;
      // Gli auricolari Bluetooth (Android 12+) vanno con il loro permesso: si chiede
      // prima di entrare, così la chiamata parte già con loro.
      await _foreground.askBluetooth();
      if (stale()) return;
      // L'avviso fisso parte subito, con l'app in primo piano e il permesso del
      // microfono già dato: Android non lo lascia avviare dal background, e chi blocca
      // lo schermo mentre entra resterebbe senza microfono. Se l'ingresso non riesce,
      // o si esce prima, lo ferma [_teardown].
      _startForeground(attempt);
      final roomId = await repo.open(channel.id);
      // Aprendo si è già dentro: la sessione serve anche per chiuderla se intanto
      // si è usciti.
      final uid = agoraUidFor(userId);
      sessionId = await repo.join(roomId, uid);
      if (stale()) return;
      final ticket = await repo.ticket(roomId);
      if (stale()) return;
      final joining = engine = newEngine();
      _engine = joining;
      _speakSub = joining.speaking.listen((s) {
        if (attempt == _attempt && state.isActive) {
          state = state.copyWith(speaking: s);
        }
      });
      _failSub = joining.failures.listen((e) => _drop(attempt, e.message));
      await joining.join(
        ticket,
        uid,
        refreshToken: () async => (await repo.ticket(roomId)).token,
      );
      if (stale()) return;
      // Dentro: da qui sessione e motore sono della chiamata (li chiude [leave]).
      state = state.copyWith(
        phase: VoicePhase.inRoom,
        roomId: roomId,
        sessionId: sessionId,
        since: clock(),
      );
      sessionId = null;
      engine = null;
      // Muto e vivavoce toccati durante la connessione arrivano ora al motore.
      unawaited(_applyMute());
      unawaited(_applySpeaker());
      // Subito il primo segno di vita: il server sa che è un'app aggiornata (segni di
      // vita fitti, regola del silenzio) e gli altri vedono già il microfono giusto.
      _missedBeats = 0;
      _confirm = false;
      _spoke = true;
      unawaited(_beat(attempt));
      _heartbeat = Timer.periodic(
        voiceBeatEvery,
        (_) => _beat(attempt, periodic: true),
      );
      _onResume = _OnResume(() => _resumed(attempt));
      _roomsSub = repo.watchOpenRooms().listen((rooms) {
        if (attempt == _attempt &&
            state.phase == VoicePhase.inRoom &&
            rooms.every((r) => r.id != roomId)) {
          unawaited(_beat(attempt, endedMessage: voiceClosedMessage));
        }
      }, onError: (Object _) {});
    } catch (e) {
      if (!stale()) {
        final teardown = _teardown();
        state = VoiceCallState(
          phase: VoicePhase.error,
          channel: channel,
          error: _messageOf(e),
        );
        ref.read(audioFocusProvider.notifier).release(AudioUse.chiamata);
        await teardown;
      }
    } finally {
      if (engine != null) {
        try {
          await engine.dispose();
        } catch (_) {}
      }
      if (sessionId != null) await _leaveOnServer(repo, sessionId);
    }
  }

  /// Esce dalla stanza (se si era gli ultimi, si chiude), anche durante la
  /// connessione. Finisce quando anche il server ha registrato l'uscita.
  Future<void> leave() {
    _attempt++;
    final closing = _settled = _close();
    state = const VoiceCallState();
    ref.read(audioFocusProvider.notifier).release(AudioUse.chiamata);
    return closing;
  }

  Future<void> toggleMute() async {
    state = state.copyWith(muted: !state.muted);
    // In connessione il motore non è ancora pronto: il muto arriva appena dentro.
    await _applyMute();
    // Gli altri vedono subito il microfono barrato.
    await _beat(_attempt);
  }

  Future<void> toggleSpeakerphone() async {
    state = state.copyWith(speakerphone: !state.speakerphone);
    await _applySpeaker();
  }

  /// Chiude la chiamata attuale: subito motore, segno di vita e avviso; poi,
  /// dopo l'ingresso o l'uscita ancora in corso, l'uscita sul server. Un ingresso
  /// ancora in connessione chiude da sé la sua sessione.
  Future<void> _close() {
    final sessionId = state.sessionId;
    final previous = _settled;
    final repo = ref.read(voiceRepositoryProvider);
    final teardown = _teardown();
    return () async {
      await teardown;
      await previous;
      if (sessionId != null) await _leaveOnServer(repo, sessionId);
    }();
  }

  /// Dice al server che si è usciti. Se non risponde, chi viene dopo non aspetta: si
  /// riprova in sottofondo (altrimenti si resterebbe in elenco fino alla scadenza dei
  /// segni di vita). Se intanto si è rientrati con la stessa sessione, non la si chiude.
  Future<void> _leaveOnServer(VoiceRepository repo, String sessionId) async {
    try {
      await repo.leave(sessionId);
      return;
    } catch (_) {}
    unawaited(() async {
      for (final wait in const [3, 10, 30]) {
        await Future<void>.delayed(Duration(seconds: wait));
        if (!ref.mounted || state.sessionId == sessionId) return;
        try {
          await repo.leave(sessionId);
          return;
        } catch (_) {}
      }
    }());
  }

  /// "Sono qui": azzera il conto del silenzio (o di chi è rimasto solo) e toglie
  /// l'avviso; il server lo sa con il segno di vita che parte subito.
  Future<void> stay() async {
    if (state.phase != VoicePhase.inRoom) return;
    _confirm = true;
    _clearLeaving();
    await _beat(_attempt);
  }

  /// La chiamata è caduta (sessione chiusa dal server, rete assente, connessione
  /// persa): si esce del tutto e lo si dice, anche con la stanza ridotta a striscia.
  void _drop(int attempt, String message) {
    if (attempt != _attempt || state.phase != VoicePhase.inRoom) return;
    _attempt++;
    final channel = state.channel;
    _settled = _close();
    state = VoiceCallState(
      phase: VoicePhase.error,
      channel: channel,
      error: message,
    );
    ref.read(audioFocusProvider.notifier).release(AudioUse.chiamata);
    messengerKey.currentState?.showSnackBar(SnackBar(content: Text(message)));
    // Schermo spento o altra app: lo si viene a sapere dal telefono.
    if (voiceAppAway && channel != null) {
      unawaited(
        _nudge.show('Stanza vocale', message, route: _routeOf(channel)),
      );
    }
  }

  static String _routeOf(Channel channel) => '/chat/${channel.slug}?stanza=1';

  /// Segno di vita: dice al server che si è dentro, se si è parlato e se si è toccato
  /// "Sono qui". Dalla risposta: l'avviso se manca poco all'uscita per silenzio; il
  /// rientro, se il server ci aveva perso ma l'audio va ancora; l'uscita con il suo
  /// motivo, se la sessione è finita. Tre minuti senza risposte e la chiamata finisce.
  Future<void> _beat(
    int attempt, {
    bool periodic = false,
    String endedMessage = voiceLeftMessage,
    bool rejoined = false,
  }) async {
    if (attempt != _attempt) return;
    final sessionId = state.sessionId;
    if (sessionId == null) return;
    final repo = ref.read(voiceRepositoryProvider);
    final spoke = _spoke = _spoke || (_engine?.takeVoice() ?? false);
    final confirm = _confirm;
    final VoiceBeat beat;
    try {
      beat = await repo.beat(
        sessionId,
        muted: state.muted,
        spoke: spoke,
        confirm: confirm,
      );
    } catch (_) {
      if (periodic &&
          attempt == _attempt &&
          ++_missedBeats >= _maxMissedBeats) {
        _drop(
          attempt,
          'Connessione persa: sei uscito dalla stanza. Rientra quando torna '
          'la rete.',
        );
      }
      return;
    }
    if (attempt != _attempt) return;
    _missedBeats = 0;
    if (spoke) _spoke = false;
    if (confirm) _confirm = false;
    switch (beat.state) {
      case 'ok':
        _showLeaving(attempt, beat);
      case 'lost' when !rejoined:
        await _rejoin(attempt);
      case 'left' || 'gone' || 'lost':
        _drop(attempt, endedMessage);
      default:
        _drop(attempt, voiceEndedMessage(beat));
    }
  }

  /// Il server ci aveva perso (rete assente per più di un minuto) ma la chiamata è
  /// ancora in piedi: si rientra in elenco senza toccare l'audio. Se la stanza nel
  /// frattempo non c'è più, la chiamata finisce.
  Future<void> _rejoin(int attempt) async {
    final roomId = state.roomId;
    final userId = ref.read(currentUserIdProvider);
    final repo = ref.read(voiceRepositoryProvider);
    if (roomId == null || userId == null) {
      return _drop(attempt, voiceLeftMessage);
    }
    final String sessionId;
    try {
      sessionId = await repo.join(roomId, agoraUidFor(userId));
    } catch (_) {
      return _drop(attempt, voiceLeftMessage);
    }
    if (attempt != _attempt) {
      // Usciti nel frattempo: la sessione appena riaperta si richiude.
      unawaited(_leaveOnServer(repo, sessionId));
      return;
    }
    state = state.copyWith(sessionId: sessionId);
    _spoke = true;
    await _beat(attempt, rejoined: true);
  }

  /// Mette, aggiorna o toglie l'avviso "stai per uscire" secondo la risposta del server.
  void _showLeaving(int attempt, VoiceBeat beat) {
    final nearest = beat.nearest;
    if (nearest == null || nearest.$1 > beat.warn) return _clearLeaving();
    final (left, why) = nearest;
    final first = state.leavingAt == null;
    state = state.withLeaving(ref.read(clockProvider)().add(left), why);
    _deadline?.cancel();
    _deadline = Timer(left + const Duration(seconds: 1), () => _beat(attempt));
    if (!first) return;
    final minutes = (left.inSeconds / 60).ceil();
    final soon = minutes <= 1 ? 'tra un minuto' : 'tra $minutes minuti';
    final text = why == 'alone'
        ? 'Sei rimasto solo nella stanza: $soon esci.'
        : 'Sei ancora nella stanza? Nessuno ti sente da un po\': $soon esci.';
    _warnBar = messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(text),
        duration: left,
        action: SnackBarAction(label: 'Sono qui', onPressed: stay),
      ),
    );
    final channel = state.channel;
    if (voiceAppAway && channel != null) {
      unawaited(
        _nudge.show(
          'Sei ancora nella stanza vocale?',
          '$text Apri l\'app per restare.',
          route: _routeOf(channel),
        ),
      );
    }
  }

  void _clearLeaving() {
    // Niente da togliere (il caso di quasi tutti i segni di vita).
    if (state.leavingAt == null && _warnBar == null && _deadline == null) {
      return;
    }
    _deadline?.cancel();
    _deadline = null;
    try {
      _warnBar?.close();
    } catch (_) {}
    _warnBar = null;
    unawaited(_nudge.clear());
    if (state.leavingAt != null) state = state.withLeaving(null);
  }

  // Ritorno nell'app: subito un segno di vita (se il server ci ha fatto uscire
  // mentre eravamo via, lo si dice adesso) e l'avviso fisso, se non è attivo.
  // Se c'era l'avviso "stai per uscire", tornare nell'app vale come "Sono qui".
  void _resumed(int attempt) {
    if (attempt != _attempt) return;
    unawaited(_checkForeground(attempt));
    if (state.leavingAt != null) {
      unawaited(stay());
    } else {
      unawaited(_beat(attempt));
    }
  }

  /// L'avviso fisso può non essere attivo anche dopo un avvio accettato: Android lo
  /// rifiuta dentro il servizio (o lo ferma dopo). Si chiede com'è e, se serve, si
  /// riavvia: senza, in background il microfono tacerebbe.
  Future<void> _checkForeground(int attempt) async {
    if (_foregroundOn && await _foreground.isRunning()) return;
    if (attempt == _attempt) _startForeground(attempt);
  }

  void _startForeground(int attempt) {
    final channel = state.channel;
    if (channel == null) return;
    _foregroundOn = true;
    unawaited(
      _foreground.start(channel.name).then((ok) {
        if (!ok && attempt == _attempt) _foregroundOn = false;
      }),
    );
  }

  /// Il motore riceve il muto scelto dall'utente, più quello mentre si registra
  /// un vocale o un replay (che finita la registrazione torna come prima).
  Future<void> _applyMute() async {
    final engine = _engine;
    if (engine == null || state.phase != VoicePhase.inRoom) return;
    try {
      await engine.setMuted(state.muted || _recording);
    } catch (_) {}
  }

  Future<void> _applySpeaker() async {
    final engine = _engine;
    if (engine == null || state.phase != VoicePhase.inRoom) return;
    try {
      await engine.setSpeakerphone(state.speakerphone);
    } catch (_) {}
  }

  void _leaveIfActive() {
    if (ref.mounted && state.phase != VoicePhase.idle) leave();
  }

  Future<bool> _microphoneAllowed() async {
    if (AppConfig.isDemo) return true;
    // Serve solo per chiedere il permesso: poi si libera.
    final recorder = AudioRecorder();
    try {
      return await recorder.hasPermission();
    } catch (_) {
      return false;
    } finally {
      unawaited(recorder.dispose().catchError((_) {}));
    }
  }

  /// Ferma subito motore, segno di vita e avviso della chiamata attuale.
  Future<void> _teardown() async {
    _heartbeat?.cancel();
    _heartbeat = null;
    _deadline?.cancel();
    _deadline = null;
    try {
      _warnBar?.close();
    } catch (_) {}
    _warnBar = null;
    unawaited(_nudge.clear());
    _onResume?.dispose();
    _onResume = null;
    // Senza await: il future di cancel() vive nella zona radice e nei test con
    // il tempo finto non si completerebbe mai.
    _speakSub?.cancel();
    _speakSub = null;
    _failSub?.cancel();
    _failSub = null;
    _roomsSub?.cancel();
    _roomsSub = null;
    if (_foregroundOn) {
      _foregroundOn = false;
      unawaited(_foreground.stop());
    }
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      // Con un tempo massimo: un motore che non risponde non blocca chi viene dopo.
      try {
        await engine.dispose().timeout(const Duration(seconds: 12));
      } catch (_) {}
    }
  }

  static bool _isRecording(Set<AudioUse> uses) =>
      uses.contains(AudioUse.registrazioneVocale) ||
      uses.contains(AudioUse.registrazioneReplay);

  static String _messageOf(Object e) => e is VoiceException
      ? e.message
      : friendlyError(e, action: 'Non riesco a entrare nella stanza');
}

final voiceCallProvider = NotifierProvider<VoiceCall, VoiceCallState>(
  VoiceCall.new,
);

/// Chiama [onResume] a ogni ritorno dell'app in primo piano.
class _OnResume with WidgetsBindingObserver {
  _OnResume(this.onResume) {
    WidgetsBinding.instance.addObserver(this);
  }

  final void Function() onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }

  void dispose() => WidgetsBinding.instance.removeObserver(this);
}
