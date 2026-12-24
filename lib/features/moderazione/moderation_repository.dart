import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/auth/private_data.dart' show isMissingTable;
import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../chat/chat_repository.dart';
import '../rosa/rosa_repository.dart';

/// Perché si segnala; [id] è il valore nel database.
enum ReportReason {
  offese('offese', 'Offese o insulti'),
  molestie('molestie', 'Molestie o minacce'),
  sessuale('sessuale', 'Contenuto sessuale o violento'),
  datiPrivati('dati_privati', 'Dati privati di qualcuno'),
  spam('spam', 'Spam o pubblicità'),
  altro('altro', 'Altro');

  const ReportReason(this.id, this.label);
  final String id;
  final String label;

  static ReportReason parse(Object? id) =>
      values.where((r) => r.id == id).firstOrNull ?? altro;
}

/// Che cosa decide il Direttivo (i nomi sono i valori nel database): "sospendi" elimina
/// anche il messaggio segnalato.
enum ReportAction { elimina, sospendi, archivia }

/// Una segnalazione al Direttivo (tabella `content_reports`): di un messaggio, con la copia
/// di quello che si leggeva, oppure di una persona.
class ContentReport {
  const ContentReport({
    required this.id,
    required this.memberId,
    required this.reason,
    required this.createdAt,
    this.reporterId,
    this.messageId,
    this.channelId,
    this.messageAt,
    this.content = '',
    this.note = '',
    this.outcome,
    this.handledBy,
    this.handledAt,
  });

  final String id;

  /// Di chi si parla e chi ha segnalato (null: non ha più l'account).
  final String memberId;
  final String? reporterId;
  final ReportReason reason;
  final String note;
  final DateTime createdAt;

  /// Il messaggio, finché non è eliminato; canale, ora e copia restano.
  final String? messageId;
  final String? channelId;
  final DateTime? messageAt;
  final String content;

  final ReportAction? outcome;
  final String? handledBy;
  final DateTime? handledAt;

  bool get isOpen => handledAt == null;

  /// Si è segnalato un messaggio (anche se adesso non c'è più), non la persona.
  bool get aboutMessage => messageAt != null;

  factory ContentReport.fromMap(Map<String, dynamic> m) {
    DateTime? when(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toLocal() : null;
    return ContentReport(
      id: m['id'] as String,
      memberId: m['member_id'] as String,
      reporterId: m['reporter_id'] as String?,
      reason: ReportReason.parse(m['reason']),
      note: (m['note'] as String?) ?? '',
      createdAt: when(m['created_at']) ?? DateTime(2026),
      messageId: m['message_id'] as String?,
      channelId: m['channel_id'] as String?,
      messageAt: when(m['message_at']),
      content: (m['content'] as String?) ?? '',
      outcome: ReportAction.values
          .where((a) => a.name == m['outcome'])
          .firstOrNull,
      handledBy: m['handled_by'] as String?,
      handledAt: when(m['handled_at']),
    );
  }
}

abstract class ModerationRepository {
  /// Segnala al Direttivo [message] oppure, senza, la persona [memberId].
  Future<void> report({
    required String memberId,
    required ReportReason reason,
    ChatMessage? message,
    String note = '',
  });

  /// Le segnalazioni: prima quelle da decidere, poi le ultime decise (solo per il
  /// Direttivo).
  Future<List<ContentReport>> reports();
  Future<void> resolve(String reportId, ReportAction action);

  /// Le parole che il server non lascia scrivere in chat; null se il server non è ancora
  /// aggiornato. [setBannedWords] restituisce l'elenco com'è salvato (minuscolo, senza
  /// accenti né doppioni).
  Future<List<String>?> bannedWords();
  Future<List<String>> setBannedWords(List<String> words);
}

final moderationRepositoryProvider = Provider<ModerationRepository>(
  (ref) => AppConfig.isDemo
      ? DemoModerationRepository(ref)
      : SupabaseModerationRepository(ref),
);

/// Le segnalazioni per il Direttivo (vuote per gli altri). Si rileggono quando arriva il
/// messaggio automatico di una segnalazione nuova, aprendo la pagina e dopo ogni decisione.
final reportsProvider = FutureProvider<List<ContentReport>>((ref) async {
  final direttivo = ref.watch(
    profileProvider.select((p) => p.value?.isDirettivo ?? false),
  );
  if (!direttivo) return const [];
  return ref.watch(moderationRepositoryProvider).reports();
});

/// Quante cose segnalate aspettano una decisione: lo stesso messaggio, segnalato da più
/// persone, conta una volta.
final openReportsProvider = Provider<int>(
  (ref) =>
      reportCases(ref.watch(reportsProvider).value ?? const [])
          .where((c) => c.first.isOpen)
          .length,
);

/// Le segnalazioni raccolte per caso: tutte quelle aperte sullo stesso messaggio insieme
/// (si decide una volta sola), le altre da sole.
List<List<ContentReport>> reportCases(List<ContentReport> reports) {
  final cases = <String, List<ContentReport>>{};
  for (final r in reports) {
    final message = r.isOpen ? r.messageId : null;
    (cases[message ?? r.id] ??= []).add(r);
  }
  return cases.values.toList();
}

final bannedWordsProvider = FutureProvider.autoDispose<List<String>?>(
  (ref) => ref.watch(moderationRepositoryProvider).bannedWords(),
);

class SupabaseModerationRepository implements ModerationRepository {
  SupabaseModerationRepository(this._ref);
  final Ref _ref;

  SupabaseClient get _client => _ref.read(supabaseProvider);

  /// Senza la migrazione 0051 lo si dice, invece di un errore tecnico.
  Future<T> _rpc<T>(String name, Map<String, dynamic> params) async {
    try {
      return await _client.rpc(name, params: params) as T;
    } catch (e) {
      if (isMissingFunction(e)) throw const AppError(serverNotUpdated);
      rethrow;
    }
  }

  @override
  Future<void> report({
    required String memberId,
    required ReportReason reason,
    ChatMessage? message,
    String note = '',
  }) => _rpc<void>('report_content', {
    'p_reason': reason.id,
    'p_message': message?.id,
    'p_member': memberId,
    'p_note': note,
  });

  @override
  Future<List<ContentReport>> reports() async {
    try {
      final rows = await _client
          .from('content_reports')
          .select()
          .order('handled_at', ascending: false, nullsFirst: true)
          .order('created_at', ascending: false)
          .limit(100);
      return rows.map(ContentReport.fromMap).toList();
    } catch (e) {
      if (isMissingTable(e)) return const [];
      rethrow;
    }
  }

  @override
  Future<void> resolve(String reportId, ReportAction action) => _rpc<void>(
    'resolve_report',
    {'p_report': reportId, 'p_action': action.name},
  );

  @override
  Future<List<String>?> bannedWords() async {
    try {
      return List<String>.from(await _client.rpc('banned_words') as List);
    } catch (e) {
      if (isMissingFunction(e)) return null;
      rethrow;
    }
  }

  @override
  Future<List<String>> setBannedWords(List<String> words) async =>
      List<String>.from(
        await _rpc<List<dynamic>>('set_banned_words', {'p_words': words}),
      );
}

/// Segnalazioni in memoria per la demo e i test: come sul server, l'avviso arriva nella
/// Sala Direttivo e le decisioni toccano davvero chat e rosa.
class DemoModerationRepository implements ModerationRepository {
  DemoModerationRepository(this._ref);
  final Ref _ref;

  final _reports = <ContentReport>[];
  var _words = <String>[];

  ChatRepository get _chat => _ref.read(chatRepositoryProvider);
  DateTime get _now => _ref.read(clockProvider)();

  @override
  Future<void> report({
    required String memberId,
    required ReportReason reason,
    ChatMessage? message,
    String note = '',
  }) async {
    if (message != null && _reports.any((r) => r.messageId == message.id)) {
      return;
    }
    _reports.insert(
      0,
      ContentReport(
        id: 'segnalazione-${_reports.length + 1}',
        memberId: memberId,
        reporterId: _ref.read(currentUserIdProvider),
        reason: reason,
        note: note,
        createdAt: _now,
        messageId: message?.id,
        channelId: message?.channelId,
        messageAt: message?.createdAt,
        content: message?.summary ?? '',
      ),
    );
    // Segnalato uno del Direttivo: in Sala l'avviso lo leggerebbe anche lui.
    final direttivo = [
      for (final m in await _ref.read(rosaRepositoryProvider).watchAll().first)
        if (m.active && m.role == ClubRole.direttivo) m.id,
    ];
    if (direttivo.length > 1 && direttivo.contains(memberId)) return;
    final chat = _chat;
    if (chat is DemoChatRepository) {
      chat.receive(
        ChatMessage(
          id: newMessageId(),
          channelId: 'c-direttivo',
          isSystem: true,
          body:
              'È arrivata una segnalazione. Si guarda da Sala Direttivo, alla voce '
              'Segnalazioni.',
          meta: const {'type': 'report'},
          createdAt: _now,
        ),
      );
    }
  }

  @override
  Future<List<ContentReport>> reports() async => List.of(_reports);

  @override
  Future<void> resolve(String reportId, ReportAction action) async {
    final report = _reports.firstWhere((r) => r.id == reportId);
    final messageId = report.messageId;
    final message = messageId == null ? null : await _chat.message(messageId);
    if (action != ReportAction.archivia && message != null) {
      await _chat.delete(message);
    }
    if (action == ReportAction.sospendi) {
      final rosa = _ref.read(rosaRepositoryProvider);
      for (final m in await rosa.watchAll().first) {
        if (m.id == report.memberId) await rosa.save(m.copyWith(active: false));
      }
    }
    for (final (i, r) in _reports.indexed) {
      if (r.id != reportId && (messageId == null || r.messageId != messageId)) {
        continue;
      }
      _reports[i] = ContentReport(
        id: r.id,
        memberId: r.memberId,
        reporterId: r.reporterId,
        reason: r.reason,
        note: r.note,
        createdAt: r.createdAt,
        messageId: action == ReportAction.archivia ? r.messageId : null,
        channelId: r.channelId,
        messageAt: r.messageAt,
        content: r.content,
        outcome: action,
        handledBy: _ref.read(currentUserIdProvider),
        handledAt: _now,
      );
    }
  }

  @override
  Future<List<String>?> bannedWords() async => List.of(_words);

  @override
  Future<List<String>> setBannedWords(List<String> words) async => _words = {
    for (final w in words)
      if (w.trim().isNotEmpty) w.trim().toLowerCase(),
  }.toList()..sort();
}
