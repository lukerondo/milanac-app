import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../features/rosa/member.dart';
import 'member_photo.dart';

/// I volti di un gruppo, uno sopra l'altro: al massimo [max], poi "+3".
class Faces extends StatelessWidget {
  const Faces(
    this.members, {
    super.key,
    required this.what,
    this.max = 7,
    this.size = 30,
  });
  final List<Member> members;

  /// Che cosa fanno, per i lettori di schermo: "pronti", "presenti stasera".
  final String what;
  final int max;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final step = size * .7;
    final shown = members.take(max).toList();
    final extra = members.length - shown.length;
    return Semantics(
      label:
          '${members.length} $what: '
          '${members.map((m) => m.displayName).join(', ')}',
      excludeSemantics: true,
      child: SizedBox(
        height: size,
        child: Stack(
          children: [
            for (final (i, m) in shown.indexed)
              Positioned(
                left: i * step,
                child: Container(
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.surface,
                  ),
                  child: MemberAvatar(member: m, radius: size / 2 - 1.5),
                ),
              ),
            if (extra > 0)
              Positioned(
                // Dopo l'ultimo volto, non sopra.
                left: (shown.length - 1) * step + size + 5,
                top: 0,
                bottom: 0,
                child: Center(
                  child: Text(
                    '+$extra',
                    style: TextStyle(
                      fontFamily: sportFont,
                      fontSize: size / 2,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "Marco", "Marco e Luca", "Marco, Luca e altri 6": i nomi di un gruppo in poche parole.
String namesInBrief(List<Member> members) {
  final names = [for (final m in members) m.displayName];
  return switch (names.length) {
    0 => '',
    1 => names[0],
    2 => '${names[0]} e ${names[1]}',
    3 => '${names[0]}, ${names[1]} e ${names[2]}',
    _ => '${names[0]}, ${names[1]} e altri ${names.length - 2}',
  };
}
