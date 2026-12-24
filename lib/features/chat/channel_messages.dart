import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/auth/providers.dart';
import '../../core/errors.dart';
import 'chat_repository.dart';

/// La conversazione caricata di un canale.
class ChannelHistory {
  const ChannelHistory({
    this.messages = const [],
    this.deleted = const {},
    this.hasMore = false,
    this.loadingMore = false,
    this.loadMoreFailed = false,
    this.gap = false,
  });

  /// Dal più recente al più vecchio, senza doppioni.
  final List<ChatMessage> messages;

  /// Messaggi eliminati mentre la conversazione era aperta: le loro citazioni
  /// diventano "Messaggio non più disponibile".
  final Set<String> deleted;

  /// Sul server ci sono messaggi più vecchi, da caricare scorrendo in cima.
  final bool hasMore;
  final bool loadingMore;
  final bool loadMoreFailed;

  /// Dopo una riconnessione con molte novità mancano messaggi tra quelli già visti
  /// e i più recenti: si recuperano a pagine e, finché mancano, il canale non si
  /// segna letto (si segnerebbero anche quelli mai caricati).
  final bool gap;
}

/// Com'è andato un invio: [error] se il messaggio non è partito (resta "non inviato"
/// nella conversazione e si riprova toccandolo); [quoteDropped] se è partito senza
/// citazione perché il messaggio citato è stato eliminato nel frattempo; [refused] è il
/// messaggio che il server rifiuta per quello che c'è scritto (una parola non ammessa).
typedef SendReport = ({Object? error, bool quoteDropped, ChatMessage? refused});

/// I messaggi di un canale: i più recenti in tempo reale, i precedenti a pagine
/// scorrendo in cima, quelli appena scritti subito (prima che il server li salvi) e
/// senza quelli eliminati, anche da altri (lo stream del canale non lo sa).
final messagesProvider = StreamNotifierProvider.autoDispose
    .family<ChannelMessages, ChannelHistory, String>(ChannelMessages.new);

class ChannelMessages extends StreamNotifier<ChannelHistory> {
  ChannelMessages(this.channelId);
  final String channelId;

  /// Tutti i messaggi conosciuti, per id: un messaggio ripetuto dallo stream (dopo una
  /// riconnessione) o arrivato sia dallo stream sia da una pagina compare una volta.
  final _known = <String, ChatMessage>{};

  /// Eliminati: lo stream del canale continua a riportarli, si scartano.
  final _deleted = <String>{};

  /// Inviati da qui e salvati, ma non ancora arrivati dallo stream (tempo reale lento
  /// o giù): restano anche se mancano dall'elenco dei più recenti.
  final _unconfirmed = <String>{};

  StreamController<ChannelHistory>? _out;
  String? _userId;

  /// Messaggi più vecchi sul server: null finché non arriva il primo elenco.
  bool? _hasMore;
  bool _loadingMore = false;
  bool _loadMoreFailed = false;

  /// La pagina precedente in arrivo: chi la chiede di nuovo aspetta quella.
  Future<void>? _pending;

  /// Una pagina intera di messaggi già visti con la stessa ora: si va oltre.
  DateTime? _stuckAt;

  /// Cambia con l'account e quando si riparte dai più recenti (buco dopo una
  /// riconnessione): le pagine chieste prima si scartano.
  int _generation = 0;

  /// L'ora dell'ultimo messaggio visto prima di un buco (vedi [_checkGap]): quelli
  /// dopo, fino ai più recenti caricati, si stanno recuperando. Null se non manca
  /// niente.
  DateTime? _gapAfter;
  bool _catchingUp = false;

  /// Pagine recuperate di fila per chiudere un buco: se ne mancano di più, il resto
  /// arriva scorrendo in cima (o alla prossima novità).
  static const _catchUpPages = 10;

  /// Se le pagine del buco non arrivano (rete instabile) e nel canale non arriva
  /// nessuna novità che rilanci il recupero, si riprova da soli dopo 5, 10, 30 secondi
  /// (poi ogni 30): finché manca qualcosa il canale non si segna letto.
  static const _catchUpRetryDelays = [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 30),
  ];
  Timer? _catchUpRetry;
  int _catchUpFailures = 0;

  /// La conversazione resta in memoria, anche uscendo dalla pagina, finché un
  /// messaggio scritto qui sta partendo o non è partito: al ritorno lo si ritrova.
  KeepAliveLink? _hold;

  /// Gli invii partono uno alla volta, nell'ordine in cui sono stati scritti.
  Future<void> _queue = Future.value();

  @override
  Stream<ChannelHistory> build() {
    final userId = ref.watch(currentUserIdProvider);
    final repo = ref.watch(chatRepositoryProvider);
    // Ricostruendo (nuovo tentativo del tempo reale) Riverpod lascia cadere i
    // "tieni in memoria" di prima: si riprende qui sotto, se serve.
    _hold = null;
    if (userId != _userId) {
      // Un altro account sullo stesso telefono: si riparte da zero.
      _userId = userId;
      _known.clear();
      _deleted.clear();
      _unconfirmed.clear();
      _hasMore = null;
      _loadingMore = false;
      _loadMoreFailed = false;
      _pending = null;
      _stuckAt = null;
      _gapAfter = null;
      _generation++;
    }
    _holdWhilePending();
    if (userId == null) return Stream.value(const ChannelHistory());
    // Senza nessuno che guarda (pagina chiusa con un messaggio in sospeso) Riverpod
    // mette lo stream in pausa: niente copie accumulate, l'ultima arriva alla ripresa.
    final out = _out = StreamController<ChannelHistory>(onResume: _emit);
    var failed = false;
    final subs = <StreamSubscription<Object>>[
      repo.watchDeletions().listen(_onDeleted, onError: (Object _) {}),
      // Un errore del tempo reale fa ripartire lo stream (nuovi tentativi del
      // provider) senza perdere quello che si vede.
      repo
          .watchMessages(channelId)
          .listen(
            _onRecent,
            onError: (Object e, StackTrace st) {
              failed = true;
              out.addError(e, st);
            },
            onDone: () {
              // Chiuso dal server senza errore: si riapre, altrimenti la conversazione
              // smetterebbe di aggiornarsi senza dirlo.
              if (!failed && !out.isClosed) {
                out.addError(const AppError('Conversazione non aggiornata'));
              }
            },
          ),
    ];
    ref.onDispose(() {
      for (final s in subs) {
        s.cancel();
      }
      _catchUpRetry?.cancel();
      _catchUpRetry = null;
      out.close();
    });
    return out.stream;
  }

  void _emit() {
    _holdWhilePending();
    final out = _out;
    if (out == null || out.isClosed || out.isPaused) return;
    out.add(
      ChannelHistory(
        messages: _known.values.toList()..sort(compareNewestFirst),
        deleted: Set.of(_deleted),
        hasMore: _hasMore ?? false,
        loadingMore: _loadingMore,
        loadMoreFailed: _loadMoreFailed,
        gap: _gapAfter != null,
      ),
    );
  }

  void _holdWhilePending() {
    if (!ref.mounted) return;
    if (_known.values.any((m) => m.isLocal)) {
      _hold ??= ref.keepAlive();
    } else {
      _hold?.close();
      _hold = null;
    }
  }

  /// I più recenti dallo stream del canale.
  void _onRecent(List<ChatMessage> rows) {
    final fresh = [
      for (final m in rows)
        if (!_deleted.contains(m.id)) m,
    ];
    if (fresh.isNotEmpty) {
      final ids = {for (final m in fresh) m.id};
      final oldest = fresh
          .map((m) => m.createdAt)
          .reduce((a, b) => a.isBefore(b) ? a : b);
      if (rows.length >= chatRecentLimit) _checkGap(ids, oldest);
      // Un messaggio che conoscevamo manca tra i più recenti pur essendo più nuovo
      // del più vecchio di loro: è stato eliminato mentre lo stream era scollegato
      // (riconnettendosi ricarica dal server, ma le eliminazioni perse non arrivano).
      _known.removeWhere(
        (id, m) =>
            !ids.contains(id) &&
            !m.isLocal &&
            !_unconfirmed.contains(id) &&
            m.createdAt.isAfter(oldest),
      );
      for (final m in fresh) {
        _known[m.id] = _merge(_known[m.id], m);
        _unconfirmed.remove(m.id);
      }
    }
    _hasMore ??= rows.length >= chatRecentLimit;
    // Un buco ancora aperto (anche se il recupero non era riuscito) si recupera ora:
    // una novità dal server vuol dire che la rete c'è.
    final recover = _gapAfter != null && !_catchingUp;
    if (recover) _loadMoreFailed = false;
    _emit();
    if (recover) unawaited(_catchUp());
  }

  /// Una pagina intera di più recenti senza nessuno di quelli già visti: dopo una
  /// riconnessione ne sono arrivati più di una pagina, e quelli in mezzo non
  /// arriverebbero né dallo stream né scorrendo in cima (le pagine partono dal più
  /// vecchio caricato). Si tengono solo i più recenti e si recupera all'indietro.
  void _checkGap(Set<String> ids, DateTime oldest) {
    DateTime? lastSeen;
    for (final m in _known.values) {
      // I propri appena inviati non dicono che cosa è arrivato prima di loro.
      if (m.isLocal || _unconfirmed.contains(m.id)) continue;
      if (ids.contains(m.id)) return; // si sovrappongono: niente buco
      final at = m.createdAt;
      if (at.isBefore(oldest) && (lastSeen == null || at.isAfter(lastSeen))) {
        lastSeen = at;
      }
    }
    if (lastSeen == null) return;
    _known.removeWhere(
      (id, m) =>
          !m.isLocal && !ids.contains(id) && !m.createdAt.isAfter(oldest),
    );
    _unconfirmed.removeWhere((id) => !_known.containsKey(id));
    final gap = _gapAfter;
    _gapAfter = gap != null && gap.isBefore(lastSeen) ? gap : lastSeen;
    _hasMore = true;
    _stuckAt = null;
    _loadingMore = false;
    _loadMoreFailed = false;
    _pending = null;
    _generation++;
  }

  /// Recupera all'indietro i messaggi del buco, una pagina dopo l'altra.
  Future<void> _catchUp() async {
    if (_catchingUp) return;
    _catchingUp = true;
    try {
      for (var i = 0; i < _catchUpPages; i++) {
        if (!ref.mounted ||
            _gapAfter == null ||
            _hasMore != true ||
            _loadMoreFailed) {
          return;
        }
        await loadMore();
      }
    } finally {
      _catchingUp = false;
      _retryCatchUpLater();
    }
  }

  void _retryCatchUpLater() {
    _catchUpRetry?.cancel();
    _catchUpRetry = null;
    if (!ref.mounted || _gapAfter == null || !_loadMoreFailed) {
      _catchUpFailures = 0;
      return;
    }
    final delays = _catchUpRetryDelays;
    final delay = delays[math.min(_catchUpFailures, delays.length - 1)];
    _catchUpFailures++;
    _catchUpRetry = Timer(delay, () {
      _catchUpRetry = null;
      if (!ref.mounted || _gapAfter == null || _catchingUp) return;
      _loadMoreFailed = false;
      _emit();
      unawaited(_catchUp());
    });
  }

  /// Il messaggio [m] dal server al posto di quello che c'era ([old]).
  static ChatMessage _merge(ChatMessage? old, ChatMessage m) {
    if (old == null) return m;
    // Quando il messaggio citato viene eliminato il database toglie il riferimento:
    // nella conversazione aperta la citazione resta, come "non più disponibile".
    final lostQuote = m.replyTo == null && !old.isLocal ? old.replyTo : null;
    // Un sondaggio chiuso non si riapre: una copia vecchia arrivata dopo (tempo reale
    // in ritardo) non lo fa tornare aperto.
    final closedAt = old.isPoll ? old.meta['closed_at'] : null;
    return m.copyWith(
      replyTo: lostQuote,
      meta: closedAt != null && m.isPoll && m.meta['closed_at'] == null
          ? {...m.meta, 'closed_at': closedAt}
          : null,
      // Foto e vocale appena inviati da qui: restano quelli in memoria (niente download).
      localImage: m.imagePath == null ? null : old.localImage,
      localAudio: m.audioPath == null ? null : old.localAudio,
    );
  }

  void _onDeleted(String id) {
    _deleted.add(id);
    _unconfirmed.remove(id);
    if (_known.remove(id) != null) _emit();
  }

  /// La pagina di messaggi precedenti (scorrendo in cima alla conversazione).
  Future<void> loadMore() {
    if (_hasMore != true) return Future.value();
    final pending = _pending;
    if (pending != null) return pending;
    final load = _pending = _loadPage();
    unawaited(
      load.whenComplete(() {
        if (identical(_pending, load)) _pending = null;
      }),
    );
    return load;
  }

  Future<void> _loadPage() async {
    final server = _known.values.where((m) => !m.isLocal);
    if (server.isEmpty) return;
    final oldest = server
        .map((m) => m.createdAt)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final generation = _generation;
    _loadingMore = true;
    _loadMoreFailed = false;
    _emit();
    try {
      // Fino all'ora del più vecchio compresa, e un millisecondo oltre (il web non ha
      // i microsecondi): i messaggi con la stessa ora non si perdono, i doppioni si
      // tolgono per id. Se una pagina intera era già nota si va oltre quell'ora.
      final before = _stuckAt == oldest
          ? oldest.subtract(const Duration(milliseconds: 1))
          : oldest.add(const Duration(milliseconds: 1));
      final page = await ref
          .read(chatRepositoryProvider)
          .olderMessages(channelId, before);
      if (generation != _generation) return;
      var added = 0;
      for (final m in page) {
        if (_deleted.contains(m.id) || _known.containsKey(m.id)) continue;
        _known[m.id] = m;
        added++;
      }
      if (page.length < chatPageSize) _hasMore = false;
      _stuckAt = added == 0 ? oldest : null;
      // Le pagine sono arrivate fino all'ultimo messaggio visto prima del buco.
      final gap = _gapAfter;
      if (gap != null &&
          (page.length < chatPageSize ||
              page.any((m) => !m.createdAt.isAfter(gap)))) {
        _gapAfter = null;
      }
    } catch (_) {
      if (generation == _generation) _loadMoreFailed = true;
    } finally {
      if (generation == _generation) {
        _loadingMore = false;
        _emit();
      }
    }
  }

  /// Scrive un messaggio: compare subito ("in invio") e diventa quello del server
  /// appena salvato, anche se il tempo reale è giù.
  Future<SendReport> send({
    String? body,
    Uint8List? image,
    Uint8List? audio,
    int? durationS,
    String? replyTo,
    Map<String, dynamic>? meta,
  }) {
    final m = ChatMessage(
      id: newMessageId(),
      channelId: channelId,
      authorId: ref.read(currentUserIdProvider),
      body: body,
      localImage: image,
      localAudio: audio,
      durationS: audio == null ? null : durationS,
      replyTo: replyTo,
      meta: meta ?? const {},
      createdAt: DateTime.now(),
      sending: true,
    );
    _known[m.id] = m;
    _emit();
    return _enqueue(m);
  }

  /// Riprova un messaggio non partito (con lo stesso id: se in realtà era arrivato,
  /// non si duplica).
  Future<SendReport> retry(String id) {
    final m = _known[id];
    if (m == null || !m.failed) {
      return Future.value((error: null, quoteDropped: false, refused: null));
    }
    final again = m.copyWith(sending: true, failed: false);
    _known[id] = again;
    _emit();
    return _enqueue(again);
  }

  /// Un messaggio cambiato sul server da qui (sondaggio chiuso): si vede subito, anche
  /// se il tempo reale è giù.
  void updated(ChatMessage m) {
    final current = _known[m.id];
    if (current == null || current.isLocal || _deleted.contains(m.id)) return;
    _known[m.id] = _merge(current, m);
    _emit();
  }

  /// Reagisce al messaggio [id] con [emoji] (null: toglie la propria reazione). La
  /// reazione si vede subito; se il server la rifiuta torna com'era e l'errore arriva
  /// a chi ha chiamato.
  Future<void> react(String id, String? emoji) async {
    final userId = _userId;
    final before = _known[id];
    if (userId == null || before == null || before.isLocal || before.isSystem) {
      return;
    }
    if (before.reactions[userId] == emoji) return;
    final repo = ref.read(chatRepositoryProvider);
    _known[id] = before.withReaction(userId, emoji);
    _emit();
    try {
      final saved = await repo.react(before, emoji);
      if (ref.mounted) updated(saved);
    } catch (_) {
      // Com'era, salvo le reazioni degli altri arrivate nel frattempo.
      final now = _known[id];
      if (ref.mounted && now != null) {
        _known[id] = now.withReaction(userId, before.reactions[userId]);
        _emit();
      }
      rethrow;
    }
  }

  /// Toglie dalla conversazione un messaggio non partito.
  void discard(String id) {
    if (!(_known[id]?.failed ?? false)) return;
    _known.remove(id);
    _emit();
  }

  Future<SendReport> _enqueue(ChatMessage m) {
    final repo = ref.read(chatRepositoryProvider);
    final report = _queue.then((_) => _deliver(repo, m));
    _queue = report.then((_) {}, onError: (Object _) {});
    return report;
  }

  Future<SendReport> _deliver(ChatRepository repo, ChatMessage m) async {
    var message = m;
    var quoteDropped = false;
    while (true) {
      try {
        final saved = await repo.send(
          channelId,
          id: message.id,
          body: message.body,
          image: message.localImage,
          audio: message.localAudio,
          durationS: message.durationS,
          replyTo: message.replyTo,
          meta: message.meta.isEmpty ? null : message.meta,
        );
        _sent(message, saved);
        return (error: null, quoteDropped: quoteDropped, refused: null);
      } catch (e) {
        if (e is PostgrestException && e.code == '23505') {
          // Era già arrivato (si era persa la risposta): niente doppione.
          _sent(message, null);
          return (error: null, quoteDropped: quoteDropped, refused: null);
        }
        final quote = message.replyTo;
        if (quote != null && !await _exists(repo, quote)) {
          // Il messaggio citato è stato eliminato e il database rifiuta la risposta:
          // si invia senza citazione (un vocale non va perso).
          quoteDropped = true;
          message = message.copyWith(removeReply: true);
          _put(message);
          continue;
        }
        _put(message.copyWith(sending: false, failed: true));
        // Le regole del database parlano con questo codice. Di un sondaggio non si
        // corregge il testo dalla riga di scrittura: resta "non inviato".
        final wording =
            e is PostgrestException &&
            e.code == 'P0001' &&
            message.hasText &&
            message.meta.isEmpty;
        return (
          error: e,
          quoteDropped: quoteDropped,
          refused: wording ? message : null,
        );
      }
    }
  }

  Future<bool> _exists(ChatRepository repo, String id) async {
    try {
      return await repo.message(id) != null;
    } catch (_) {
      return true; // senza rete non si sa: resta "non inviato" e si riproverà
    }
  }

  /// Salvato dal server ([saved]; null se c'era già).
  void _sent(ChatMessage local, ChatMessage? saved) {
    final current = _known[local.id];
    // Tolto nel frattempo (cambio di account) o già arrivato dallo stream.
    if (current == null || !current.isLocal) return;
    _known[local.id] = saved == null
        ? local.copyWith(sending: false, failed: false)
        : _merge(local, saved);
    _unconfirmed.add(local.id);
    _emit();
  }

  /// Aggiorna un messaggio ancora locale (non se nel frattempo è arrivato dal server:
  /// per esempio salvato anche se la risposta si è persa).
  void _put(ChatMessage m) {
    final current = _known[m.id];
    if (current == null || !current.isLocal) return;
    _known[m.id] = m;
    _emit();
  }
}
