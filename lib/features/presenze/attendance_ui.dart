import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme.dart';
import '../../shared/member_photo.dart';
import '../rosa/member.dart';
import 'attendance.dart';

/// Colori degli stati delle presenze dal tema in uso: colore (testo e icona) e fondo.
/// L'assenza automatica ("non ha risposto") resta grigia.
extension AttendanceColors on AppPalette {
  Color status(AttendanceStatus? s, {bool auto = false}) => switch (s) {
    AttendanceStatus.presente => success,
    AttendanceStatus.ritardo => warning,
    AttendanceStatus.assente => auto ? textMuted : danger,
    null => textMuted,
  };

  Color statusBg(AttendanceStatus? s) => switch (s) {
    AttendanceStatus.presente => successBg,
    AttendanceStatus.ritardo => warningBg,
    AttendanceStatus.assente => dangerBg,
    null => surfaceHigh,
  };
}

/// L'icona di ogni stato: sempre insieme al colore e alla parola.
IconData statusIcon(AttendanceStatus s) => switch (s) {
  AttendanceStatus.presente => Icons.check_rounded,
  AttendanceStatus.ritardo => Icons.schedule_rounded,
  AttendanceStatus.assente => Icons.close_rounded,
};

/// Chi non ha risposto: un trattino, non la croce di chi ha detto che non viene.
const noAnswerIcon = Icons.remove_rounded;

IconData answerIcon(AttendanceEntry e) =>
    e.auto ? noAnswerIcon : statusIcon(e.status);

/// Pulsante di una risposta: colore, icona e parola insieme.
class AttendanceStatusButton extends StatelessWidget {
  const AttendanceStatusButton({
    super.key,
    required this.status,
    required this.selected,
    this.onPressed,
    this.saving = false,
    this.fontSize = 15,
  });
  final AttendanceStatus status;

  /// La risposta data: fondo e bordo del suo colore.
  final bool selected;
  final VoidCallback? onPressed;

  /// Si sta salvando questa risposta: gira al posto dell'icona.
  final bool saving;

  /// Già con il testo grande del telefono (vedi [AttendanceButtons]).
  final double fontSize;

  static const sidePadding = 5.0;
  static const _labelStyle = TextStyle(
    fontFamily: bodyFont,
    fontWeight: FontWeight.w700,
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final enabled = onPressed != null;
    final lit = selected || saving;
    final color = enabled || lit ? p.status(status) : p.textDisabled;
    // Come nelle tavole: grigio scuro nel tema scuro, bianco nel chiaro.
    final background = lit
        ? p.statusBg(status)
        : p.isDark
        ? p.surfaceHigh
        : p.surface;
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        child: OutlinedButton(
          onPressed: enabled
              ? () {
                  Haptics.tap();
                  onPressed!();
                }
              : null,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 64),
            padding: const EdgeInsets.symmetric(horizontal: sidePadding),
            backgroundColor: background,
            foregroundColor: color,
            disabledBackgroundColor: background,
            disabledForegroundColor: color,
            side: BorderSide(
              color: lit
                  ? p.status(status)
                  : enabled
                  ? p.borderStrong
                  : p.border,
              width: 1.5,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (saving)
                Padding(
                  padding: const EdgeInsets.all(2),
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: color,
                      semanticsLabel: 'Sto salvando',
                    ),
                  ),
                )
              else
                Icon(statusIcon(status), size: 22),
              const SizedBox(height: 2),
              Text(
                status.label,
                maxLines: 1,
                softWrap: false,
                textScaler: TextScaler.noScaling,
                style: _labelStyle.copyWith(fontSize: fontSize),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// I tre pulsanti di risposta affiancati.
class AttendanceButtons extends StatelessWidget {
  const AttendanceButtons({
    super.key,
    required this.selected,
    required this.onAnswer,
    this.saving,
  });

  /// La risposta già data (null = nessuna).
  final AttendanceStatus? selected;

  /// null = risposte chiuse (pulsanti spenti).
  final ValueChanged<AttendanceStatus>? onAnswer;

  /// La risposta che si sta salvando: gli altri due pulsanti aspettano.
  final AttendanceStatus? saving;

  static const _gap = 8.0;

  /// Le tre parole hanno la stessa misura: quella con cui entra anche la più lunga (sui
  /// telefoni stretti o con il testo grande).
  static double _fontSize(BuildContext context, double width) {
    final wanted = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: 1.3)
        .scale(15);
    var widest = 0.0;
    for (final s in AttendanceStatus.values) {
      final painter = TextPainter(
        text: TextSpan(
          text: s.label,
          style: AttendanceStatusButton._labelStyle.copyWith(fontSize: wanted),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      widest = max(widest, painter.width);
      painter.dispose();
    }
    return widest <= width ? wanted : wanted * width / widest;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final fontSize = _fontSize(
        context,
        // Il bordo del pulsante ruba qualche punto.
        (box.maxWidth - 2 * _gap) / 3 -
            2 * AttendanceStatusButton.sidePadding -
            4,
      );
      return Row(
        children: [
          for (final (i, s) in AttendanceStatus.values.indexed) ...[
            if (i > 0) const SizedBox(width: _gap),
            Expanded(
              child: AttendanceStatusButton(
                status: s,
                selected: selected == s && saving == null,
                saving: saving == s,
                fontSize: fontSize,
                onPressed: onAnswer == null || saving != null
                    ? null
                    : () => onAnswer!(s),
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Titolo di un elenco della serata ("PRESENTI · 2") nel colore del suo stato.
class AttendanceGroupLabel extends StatelessWidget {
  const AttendanceGroupLabel({
    super.key,
    required this.title,
    required this.count,
    this.status,
    this.color,
  });
  final String title;
  final int count;

  /// null = senza risposta (grigio).
  final AttendanceStatus? status;

  /// Colore diverso da quello dello stato (es. oro per ciò che va sistemato).
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    '${title.toUpperCase()} · $count',
    style: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.3,
      color: color ?? context.pal.status(status),
    ),
  );
}

/// Ruolo in campo e numero di maglia ("ATT · 9"), se ci sono.
String? memberRoleLabel(Member m) {
  final parts = [
    if (m.fieldPosition != null && m.fieldPosition!.isNotEmpty)
      m.fieldPosition!,
    if (m.shirtNumber != null) '${m.shirtNumber}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// Riga di un giocatore negli elenchi delle presenze: foto, nome, dettaglio
/// (orario o motivo) e a destra ruolo e numero (o quello che serve).
class AttendanceMemberRow extends StatelessWidget {
  const AttendanceMemberRow({
    super.key,
    required this.member,
    this.isMe = false,
    this.detail,
    this.detailColor,
    this.detailLines = 1,
    this.trailing,
    this.onTap,
  });
  final Member member;
  final bool isMe;
  final String? detail;
  final Color? detailColor;

  /// Quante righe può prendere il dettaglio (per il Direttivo il motivo si legge intero).
  final int detailLines;

  /// Di solito ruolo e numero ([memberRoleLabel]).
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              MemberAvatar(member: member, radius: 19),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isMe ? '${member.displayName} (tu)' : member.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                    if (detail != null && detail!.isNotEmpty)
                      Text(
                        detail!,
                        maxLines: detailLines,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: detailColor ?? p.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                // Il nome ha la precedenza: a destra al massimo 150 punti.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: trailing,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Testo piccolo grigio a destra di una riga (ruolo e numero, o le squadre una per riga).
class RowTrailingText extends StatelessWidget {
  const RowTrailingText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    textAlign: TextAlign.end,
    style: TextStyle(fontSize: 14, color: context.pal.textMuted),
  );
}
