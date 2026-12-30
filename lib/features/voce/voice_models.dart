/// Stanza vocale aperta in un canale della chat (una sola per canale).
class VoiceRoom {
  const VoiceRoom({
    required this.id,
    required this.channelId,
    required this.openedAt,
    this.openedBy,
    this.closedAt,
  });

  final String id;
  final String channelId;
  final DateTime openedAt;
  final String? openedBy;
  final DateTime? closedAt;

  bool get isOpen => closedAt == null;

  factory VoiceRoom.fromMap(Map<String, dynamic> m) => VoiceRoom(
    id: m['id'] as String,
    channelId: m['channel_id'] as String,
    openedBy: m['opened_by'] as String?,
    openedAt: DateTime.parse(m['opened_at'] as String).toLocal(),
    closedAt: m['closed_at'] == null
        ? null
        : DateTime.parse(m['closed_at'] as String).toLocal(),
  );
}

/// Un ingresso nella stanza: chi, da quando, con il microfono acceso o spento.
class VoiceSession {
  const VoiceSession({
    required this.id,
    required this.roomId,
    required this.userId,
    required this.joinedAt,
    this.agoraUid,
    this.leftAt,
    this.muted = false,
  });

  final String id;
  final String roomId;
  final String userId;
  final DateTime joinedAt;

  /// Numero utente in Agora (vedi [agoraUidFor]): serve a capire chi sta parlando.
  final int? agoraUid;
  final DateTime? leftAt;
  final bool muted;

  bool get isActive => leftAt == null;

  VoiceSession copyWith({int? agoraUid, DateTime? leftAt, bool? muted}) =>
      VoiceSession(
        id: id,
        roomId: roomId,
        userId: userId,
        joinedAt: joinedAt,
        agoraUid: agoraUid ?? this.agoraUid,
        leftAt: leftAt ?? this.leftAt,
        muted: muted ?? this.muted,
      );

  factory VoiceSession.fromMap(Map<String, dynamic> m) => VoiceSession(
    id: m['id'] as String,
    roomId: m['room_id'] as String,
    userId: m['user_id'] as String,
    agoraUid: (m['agora_uid'] as num?)?.toInt(),
    joinedAt: DateTime.parse(m['joined_at'] as String).toLocal(),
    leftAt: m['left_at'] == null
        ? null
        : DateTime.parse(m['left_at'] as String).toLocal(),
    muted: m['muted'] as bool? ?? false,
  );
}

/// Biglietto d'ingresso in Agora, generato dalla funzione Edge `voice-token`.
class VoiceTicket {
  const VoiceTicket({
    required this.appId,
    required this.token,
    required this.channel,
  });
  final String appId;
  final String token;
  final String channel;
}

/// Qualcosa è andato storto nella stanza: [message] è già pronto per l'utente.
class VoiceException implements Exception {
  const VoiceException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Che cosa risponde il server al segno di vita (`voice_beat`, migrazione 0055).
class VoiceBeat {
  const VoiceBeat({
    required this.state,
    this.idleIn,
    this.aloneIn,
    this.warn = const Duration(minutes: 2),
    this.idleMinutes = 20,
    this.aloneMinutes = 10,
  });

  /// Ancora dentro, senza scadenze in vista.
  static const ok = VoiceBeat(state: 'ok');

  /// `ok` (dentro), `lost` (il server non ci sentiva più: se l'audio va si rientra da
  /// soli), oppure il motivo per cui la sessione è finita: `idle` (silenzio), `alone`
  /// (rimasti soli), `closed` (chiusa dal Direttivo), `removed` (canale non più
  /// visibile), `left`, `gone`.
  final String state;

  /// Fra quanto si esce per silenzio o perché soli (null: la regola non vale adesso).
  final Duration? idleIn;
  final Duration? aloneIn;

  /// Da quanto prima si avvisa.
  final Duration warn;
  final int idleMinutes;
  final int aloneMinutes;

  bool get alive => state == 'ok';

  /// La scadenza più vicina e il suo motivo (`idle` o `alone`), se c'è.
  (Duration, String)? get nearest {
    final idle = idleIn, alone = aloneIn;
    if (idle == null && alone == null) return null;
    if (alone == null || (idle != null && idle <= alone)) {
      return (idle!, 'idle');
    }
    return (alone, 'alone');
  }

  factory VoiceBeat.fromMap(Map<String, dynamic> m) {
    Duration? seconds(String key) =>
        m[key] == null ? null : Duration(seconds: (m[key] as num).toInt());
    return VoiceBeat(
      state: m['state'] as String? ?? 'ok',
      idleIn: seconds('idle_in'),
      aloneIn: seconds('alone_in'),
      warn: seconds('warn') ?? const Duration(minutes: 2),
      idleMinutes: (m['idle_minutes'] as num?)?.toInt() ?? 20,
      aloneMinutes: (m['alone_minutes'] as num?)?.toInt() ?? 10,
    );
  }
}

/// Perché la chiamata è finita, dal motivo del server: pronto per l'utente.
String voiceEndedMessage(VoiceBeat beat) => switch (beat.state) {
  'idle' =>
    'Sei uscito dalla stanza: nessuno ti ha sentito per ${beat.idleMinutes} '
        'minuti. Rientra quando vuoi.',
  'alone' =>
    'Sei uscito dalla stanza: eri da solo da ${beat.aloneMinutes} minuti. '
        'Rientra quando vuoi.',
  'closed' => voiceClosedMessage,
  'removed' => 'Non hai più accesso a questa stanza.',
  _ => voiceLeftMessage,
};

/// Il server ci ha fatto uscire dalla stanza (nessun segno di vita): lo dicono il
/// segno di vita e la funzione `voice-token` (409).
/// La stanza è stata chiusa mentre si era dentro (di solito dal Direttivo, per tutti).
const voiceClosedMessage = 'La stanza è stata chiusa.';

const voiceLeftMessage =
    'Sei uscito dalla stanza (nessun segnale per qualche minuto): rientra.';

/// Numero utente Agora ricavato dall'id del profilo: sempre lo stesso per la
/// stessa persona, così la stanza sa subito chi sta parlando. Lo stesso calcolo
/// sta nella funzione `voice-token` (il biglietto vale solo per questo numero) e
/// nel database (`agora_uid_for`).
int agoraUidFor(String userId) {
  var h = 0;
  for (final c in userId.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h == 0 ? 1 : h;
}
