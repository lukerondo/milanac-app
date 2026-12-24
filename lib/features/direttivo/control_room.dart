import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/profile.dart';
import '../../core/clock.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/big_text.dart';
import '../../shared/faces.dart';
import '../../shared/ui.dart';
import '../calendario/club_break.dart';
import '../calendario/club_event.dart';
import '../calendario/events_repository.dart';
import '../home/closing_pill.dart';
import '../presenze/attendance.dart';
import '../presenze/attendance_repository.dart';
import '../presenze/attendance_ui.dart';
import '../presenze/evening.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';

/// Stasera a colpo d'occhio, in cima alla Sala Direttivo: che cosa si gioca, quanti sono e
/// chi c'è. Toccandola si aprono le risposte. Se non si gioca dice quando si riprende.
class TonightCard extends ConsumerWidget {
  const TonightCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final today = italianDay(ref.watch(clockProvider)());
    final events = ref.watch(eventsProvider).value;
    final breaks = ref.watch(clubBreaksProvider);
    // Senza calendario e pause non si sa se stasera si gioca.
    if (events == null || breaks == null) return const SizedBox.shrink();
    final evenings = {
      for (final t in Team.values)
        t: ?eveningEvent(events, today, breaks: breaks, teams: {t}),
    };
    if (evenings.isEmpty) {
      return _RestCard(
        pause: breakOn(breaks, today, {...Team.values}),
        next: nextEvening(events, today, breaks: breaks),
      );
    }
    final members = playingTonight(
      (ref.watch(rosaProvider).value ?? const <Member>[]).where(
        (m) => m.active && m.role != ClubRole.pending,
      ),
      events,
      today,
      breaks: breaks,
    )..sort((a, b) => a.displayName.compareTo(b.displayName));
    final entries = ref.watch(attendanceProvider).value;
    final answers = {
      for (final e in entries ?? const <AttendanceEntry>[])
        if (e.date == today) e.playerId: e,
    };
    final counts = entries == null || members.isEmpty
        ? null
        : DayCounts(members.map((m) => m.id), answers);
    final here = [
      for (final s in [AttendanceStatus.presente, AttendanceStatus.ritardo])
        for (final m in members)
          if (answers[m.id]?.status == s) m,
    ];
    // Le due squadre nella stessa serata stanno su una riga sola.
    final together =
        evenings.length == Team.values.length &&
        evenings.values.map((e) => (e.title, e.startsAt)).toSet().length == 1;
    return MergeSemantics(
      child: AppCard(
        important: true,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                const SectionLabel('Stasera', gold: true),
                ClosingPill(day: today),
              ],
            ),
            const SizedBox(height: 4),
            if (together)
              _Evening(evenings.values.first)
            else
              for (final e in evenings.entries) _Evening(e.value, team: e.key),
            const SizedBox(height: 14),
            _Counts([
              for (final (icon, count, label, color) in [
                (
                  statusIcon(AttendanceStatus.presente),
                  counts?.present,
                  'Ci sono',
                  p.success,
                ),
                (
                  statusIcon(AttendanceStatus.ritardo),
                  counts?.late,
                  'In ritardo',
                  p.warning,
                ),
                (
                  statusIcon(AttendanceStatus.assente),
                  counts?.absent,
                  'Assenti',
                  p.danger,
                ),
                (
                  noAnswerIcon,
                  counts?.waiting,
                  'Senza risposta',
                  p.textSecondary,
                ),
              ])
                _Count(icon: icon, count: count, label: label, color: color),
            ]),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: here.isEmpty
                      ? Text(
                          entries == null
                              ? 'Risposte in arrivo'
                              : 'Nessuno ha ancora detto che c\'è',
                          style: TextStyle(fontSize: 14, color: p.textMuted),
                        )
                      : Faces(here, what: 'stasera', max: 8, size: 32),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, size: 22, color: p.textMuted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Che cosa si gioca e a che ora. [team] solo quando le due squadre fanno cose diverse.
class _Evening extends StatelessWidget {
  const _Evening(this.event, {this.team});
  final ClubEvent event;
  final Team? team;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final style = TextStyle(
      fontFamily: sportFont,
      fontSize: 22,
      fontWeight: FontWeight.w700,
      height: 1.25,
      color: p.text,
    );
    // Già grande di suo: con il testo al doppio "ALLENAMENTO" si spezzerebbe.
    return LimitedText(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              event.type.isMatch
                  ? matchHeadline(
                      event,
                      team ?? event.team ?? Team.milanac,
                    ).title.toUpperCase()
                  : [?team?.short, event.title.toUpperCase()].join(' – '),
              style: style,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            DateFormat('HH:mm').format(event.startsAt),
            style: style.copyWith(color: p.accentText),
          ),
        ],
      ),
    );
  }
}

/// I quattro numeri della serata in fila; con il testo grande due per riga, così le parole
/// restano intere.
class _Counts extends StatelessWidget {
  const _Counts(this.counts);
  final List<_Count> counts;

  @override
  Widget build(BuildContext context) {
    Widget row(Iterable<_Count> counts) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final c in counts) Expanded(child: c)],
    );
    return hasBigText(context)
        ? Column(
            spacing: 12,
            children: [row(counts.take(2)), row(counts.skip(2))],
          )
        : row(counts);
  }
}

/// Un numero della serata: icona, colore e parola insieme.
class _Count extends StatelessWidget {
  const _Count({
    required this.icon,
    required this.count,
    required this.label,
    required this.color,
  });
  final IconData icon;

  /// null = risposte non ancora arrivate.
  final int? count;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    // Il colore solo dove c'è qualcuno.
    final color = (count ?? 0) == 0 ? p.textMuted : this.color;
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 3),
              Text(
                '${count ?? '–'}',
                style: TextStyle(
                  fontFamily: sportFont,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: color,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, height: 1.2, color: p.textMuted),
        ),
      ],
    );
  }
}

/// Stasera non si gioca: il fine settimana o una pausa, e quando si riprende.
class _RestCard extends StatelessWidget {
  const _RestCard({required this.pause, required this.next});
  final ClubBreak? pause;
  final ({DateTime day, ClubEvent event}) next;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final day = DateFormat('EEEE d MMMM', 'it').format(next.day);
    final reason = pause?.reason ?? '';
    return AppCard(
      child: Row(
        children: [
          IconTile(
            pause == null
                ? Icons.nightlight_round
                : Icons.pause_circle_outline_rounded,
            size: 48,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pause == null ? 'STASERA RIPOSO' : 'CLUB IN PAUSA',
                  style: TextStyle(
                    fontFamily: sportFont,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${reason.isEmpty ? '' : '$reason. '}Si torna in campo $day '
                  'alle ${DateFormat('HH:mm').format(next.event.startsAt)}.',
                  style: TextStyle(fontSize: 14, color: p.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Le voci della gestione a riquadri: due per riga sul telefono, quattro dove c'è spazio,
/// una con il testo grande. Quelli della stessa riga sono alti uguali.
class ManageGrid extends StatelessWidget {
  const ManageGrid({super.key, required this.tiles});
  final List<ManageTile> tiles;

  static const _gap = 10.0;

  @override
  Widget build(BuildContext context) {
    final bigText = MediaQuery.textScalerOf(context).scale(10) > 13;
    final narrow = MediaQuery.textScalerOf(context).scale(10) * 24;
    return LayoutBuilder(
      builder: (context, box) {
        // "Regolamento" non sta in mezza riga nemmeno a 320 punti con il testo a 1,3.
        final columns = bigText || box.maxWidth < narrow
            ? 1
            : box.maxWidth < 600
            ? 2
            : 4;
        return Column(
          spacing: _gap,
          children: [
            for (var i = 0; i < tiles.length; i += columns)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: _gap,
                  children: [
                    for (var j = i; j < i + columns; j++)
                      Expanded(
                        child: j < tiles.length
                            ? tiles[j]
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Una voce della gestione: icona, nome e a che punto è ("Prossimo: lun 28 dic").
class ManageTile extends StatelessWidget {
  const ManageTile({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: AppCard(
          radius: 16,
          padding: const EdgeInsets.all(14),
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon),
              const SizedBox(height: 10),
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: p.text,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.25,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
