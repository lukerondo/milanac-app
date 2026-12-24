import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/auth/profile.dart';
import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/async_view.dart';
import '../../shared/member_photo.dart';
import '../../shared/ui.dart';
import '../calendario/club_break.dart';
import '../calendario/club_event.dart';
import '../calendario/events_repository.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'answer.dart';
import 'attendance.dart';
import 'attendance_repository.dart';
import 'attendance_ui.dart';
import 'evening.dart';

/// Presenze di stasera viste dal Direttivo: chi non ha risposto, ritardi, assenze e presenti.
/// Chi manca si segna con un tocco solo, o si sollecita; toccando un giocatore si corregge la
/// sua risposta, anche dopo le 18:30.
class TonightAttendance extends ConsumerWidget {
  const TonightAttendance({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rosa = ref.watch(rosaProvider);
    final attendance = ref.watch(attendanceProvider);
    final events = ref.watch(eventsProvider).value ?? const <ClubEvent>[];
    final breaks = ref.watch(clubBreaksProvider) ?? const <ClubBreak>[];
    final now = ref.watch(clockProvider)();

    void retry() {
      ref.invalidate(rosaProvider);
      ref.invalidate(attendanceProvider);
    }

    return AsyncView(
      value: rosa,
      onRetry: retry,
      data: (all) => AsyncView(
        value: attendance,
        onRetry: retry,
        data: (entries) => _list(
          context,
          ref,
          all: all,
          entries: entries,
          events: events,
          breaks: breaks,
          now: now,
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    WidgetRef ref, {
    required List<Member> all,
    required List<AttendanceEntry> entries,
    required List<ClubEvent> events,
    required List<ClubBreak> breaks,
    required DateTime now,
  }) {
    final p = context.pal;
    // Stasera in Italia, come sul server.
    final today = italianDay(now);
    // Solo chi ha la serata stasera (nel fine settimana chi gioca in una partita).
    final members = playingTonight(
      all.where((m) => m.active && m.role != ClubRole.pending),
      events,
      today,
      breaks: breaks,
    )..sort((a, b) => a.displayName.compareTo(b.displayName));
    final tonight = {
      for (final e in entries)
        if (e.date == today) e.playerId: e,
    };
    List<Member> withStatus(AttendanceStatus? s) => [
      for (final m in members)
        if (tonight[m.id]?.status == s) m,
    ];

    Future<void> answer(Member m, AttendanceStatus status) => answerAttendance(
      context,
      ref,
      playerId: m.id,
      playerName: m.displayName,
      day: today,
      status: status,
      current: tonight[m.id],
      // La serata della sua squadra principale; nel fine settimana quella dell'evento.
      event:
          eveningEvent(
            events,
            today,
            breaks: breaks,
            teams: {mainTeam(m.teams)},
          ) ??
          eveningEvent(events, today, breaks: breaks, teams: m.teams),
    );

    Future<void> edit(Member m) async {
      final status = await showModalBottomSheet<AttendanceStatus>(
        context: context,
        showDragHandle: true,
        builder: (_) => _EditSheet(member: m, entry: tonight[m.id]),
      );
      if (status != null && context.mounted) await answer(m, status);
    }

    Widget row(Member m) {
      final entry = tonight[m.id];
      final info = AttendanceMemberRow(
        member: m,
        detail: entry == null
            ? null
            : describeAttendance(entry) +
                  (entry.setBy != null ? ' · segnata dal Direttivo' : ''),
        detailColor: entry == null
            ? null
            : p.status(entry.status, auto: entry.auto),
        // Il motivo si legge intero: al massimo sono 200 caratteri.
        detailLines: 10,
        // Una squadra per riga: il nome accanto resta leggibile anche sui telefoni stretti.
        trailing: RowTrailingText(
          [
            for (final t in Team.values)
              if (m.teams.contains(t)) teamTabLabel(t),
          ].join('\n'),
        ),
        onTap: () => edit(m),
      );
      // Da sistemare: chi non ha risposto, anche se le 18:30 l'hanno già segnato assente.
      if (entry != null && !entry.auto) return info;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          info,
          _QuickAnswers(
            member: m,
            day: today,
            onAnswer: (status) => answer(m, status),
          ),
          const SizedBox(height: 10),
        ],
      );
    }

    List<Widget> group(String title, AttendanceStatus? status, {Color? color}) {
      final list = withStatus(status)
        // Tra gli assenti prima chi non ha risposto: è quello da sistemare.
        ..sort((a, b) {
          int auto(Member m) => tonight[m.id]?.auto ?? false ? 0 : 1;
          return auto(a).compareTo(auto(b));
        });
      return [
        const SizedBox(height: 20),
        AttendanceGroupLabel(
          title: title,
          count: list.length,
          status: status,
          color: color,
        ),
        const SizedBox(height: 8),
        if (list.isEmpty)
          Text('Nessuno.', style: TextStyle(fontSize: 14, color: p.textMuted))
        else
          AppCard(
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                for (final (i, m) in list.indexed) ...[
                  if (i > 0) const Divider(),
                  row(m),
                ],
              ],
            ),
          ),
      ];
    }

    final open = answersOpen(today, now);
    final date = DateFormat('EEEE d MMMM', 'it').format(today);
    final day = '${date[0].toUpperCase()}${date.substring(1)}';
    Widget intro(String text) => Text(
      '$day · $text',
      style: TextStyle(fontSize: 15, color: p.textSecondary),
    );
    if (members.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          intro(
            'stasera niente serata. '
            '${breakOn(breaks, today, {...Team.values}) != null ? 'Il club è in pausa: nessuna presenza da segnare.' : 'Le serate del club sono dal lunedì al venerdì, $eveningHours: '
                      'nel fine settimana le presenze si chiedono solo per gli '
                      'eventi in calendario.'}',
          ),
        ],
      );
    }
    final missing = withStatus(null);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        intro(
          '${open ? 'risposte aperte fino alle' : 'risposte chiuse alle'} '
          '$attendanceDeadlineLabel. Tocca un giocatore per correggere la sua '
          'risposta: resta registrato chi l\'ha fatto.',
        ),
        if (open && missing.isNotEmpty) ...[
          const SizedBox(height: 14),
          _Remind(missing: missing),
        ],
        // Prima chi manca: è quello che il Direttivo deve sistemare.
        ...group('Senza risposta', null, color: p.accentText),
        ...group('In ritardo', AttendanceStatus.ritardo),
        ...group('Assenti', AttendanceStatus.assente),
        ...group('Presenti', AttendanceStatus.presente),
      ],
    );
  }
}

/// I tre pulsanti sotto il nome di chi non ha risposto: un tocco e la risposta è segnata.
class _QuickAnswers extends ConsumerWidget {
  const _QuickAnswers({
    required this.member,
    required this.day,
    required this.onAnswer,
  });
  final Member member;
  final DateTime day;
  final ValueChanged<AttendanceStatus> onAnswer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final saving = ref.watch(
      savingAnswersProvider.select((s) => s[(member.id, day)]),
    );
    void answer(AttendanceStatus s) {
      Haptics.tap();
      onAnswer(s);
    }

    return Row(
      children: [
        for (final (i, s) in AttendanceStatus.values.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              button: true,
              label: 'Segna ${member.displayName} ${s.label.toLowerCase()}',
              onTap: saving == null ? () => answer(s) : null,
              excludeSemantics: true,
              child: Material(
                color: saving == s ? p.statusBg(s) : p.surfaceHigh,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: saving == null ? () => answer(s) : null,
                  child: SizedBox(
                    height: 48,
                    child: Center(
                      child: saving == s
                          ? SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: p.status(s),
                              ),
                            )
                          // Sui telefoni stretti si rimpicciolisce, non si taglia.
                          : FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      statusIcon(s),
                                      size: 20,
                                      color: p.status(s),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      s.label,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: p.status(s),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Sollecita chi non ha ancora risposto: una notifica a chi le riceve e il messaggio pronto da
/// mandare nel gruppo, che raggiunge anche gli altri.
class _Remind extends ConsumerStatefulWidget {
  const _Remind({required this.missing});
  final List<Member> missing;

  @override
  ConsumerState<_Remind> createState() => _RemindState();
}

class _RemindState extends ConsumerState<_Remind> {
  bool _sending = false;

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    final missing = widget.missing.length;
    setState(() => _sending = true);
    String text;
    try {
      final reached = await ref
          .read(attendanceRepositoryProvider)
          .remindMissing()
          .timeout(answerTimeout);
      Haptics.confirm();
      text = switch (reached) {
        null => 'Hanno già risposto tutti.',
        0 =>
          'Nessuno di loro riceve le notifiche: scrivilo nel gruppo con '
              '"Manda nel gruppo".',
        final n when n >= missing =>
          'Notifica inviata a ${n == 1 ? '1 giocatore' : '$n giocatori'}.',
        final n =>
          'Notifica inviata a $n su $missing: gli altri non le ricevono, '
              'scrivilo nel gruppo.',
      };
    } catch (e) {
      text = friendlyError(e, action: 'Sollecito non inviato');
    }
    messenger.showSnackBar(SnackBar(content: Text(text)));
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _share() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await SharePlus.instance.share(
        ShareParams(text: missingAnswersText(widget.missing)),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(friendlyError(e, action: 'Condivisione non riuscita')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton.icon(
        onPressed: _sending ? null : _send,
        icon: _sending
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : const Icon(Icons.notifications_active_rounded),
        label: Text('Sollecita chi manca (${widget.missing.length})'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _share,
        icon: const Icon(Icons.ios_share_rounded),
        label: const Text('Manda nel gruppo'),
      ),
    ],
  );
}

/// Il messaggio per il gruppo del club, con i nomi di chi non ha ancora risposto.
String missingAnswersText(List<Member> missing) {
  final names = [for (final m in missing) m.displayName];
  return names.length == 1
      ? 'Presenze di stasera: manca ${names.single}.\n'
            'Rispondi nell\'app entro le $attendanceDeadlineLabel.'
      : 'Presenze di stasera: mancano '
            '${names.take(names.length - 1).join(', ')} e ${names.last}.\n'
            'Rispondete nell\'app entro le $attendanceDeadlineLabel.';
}

/// Foglio per correggere la risposta di un giocatore: restituisce lo stato scelto.
class _EditSheet extends StatelessWidget {
  const _EditSheet({required this.member, required this.entry});
  final Member member;
  final AttendanceEntry? entry;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MemberAvatar(member: member, radius: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        member.displayName.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: sportFont,
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .5,
                          color: p.text,
                        ),
                      ),
                      Text(
                        entry == null
                            ? 'Non ha ancora risposto per stasera.'
                            : 'Ora: ${describeAttendance(entry!)}',
                        style: TextStyle(fontSize: 15, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Segna per lui (Direttivo):',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: p.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            AttendanceButtons(
              selected: entry?.status,
              onAnswer: (s) => Navigator.pop(context, s),
            ),
          ],
        ),
      ),
    );
  }
}
