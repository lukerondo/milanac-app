import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../shared/ui.dart';
import 'albo_doro_page.dart' show TrophyVisual;
import 'trophies_repository.dart';
import 'trophy.dart';
import 'trophy_editor.dart' show showTrophyDetails;

/// I trofei vinti dal club da un giorno in poi, dal più recente. I premi individuali
/// (medaglie e stelle) no: sono di un giocatore solo, e l'albo non dice quale. Nemmeno
/// quelli senza data: non si sa chi c'era.
final trophiesSinceProvider = FutureProvider.autoDispose
    .family<List<Trophy>, DateTime>((ref, since) async {
      final seasons = await ref.watch(seasonsProvider.future);
      final all = await Future.wait([
        for (final s in seasons) ref.watch(trophiesProvider(s.id).future),
      ]);
      return [
        for (final t in all.expand((list) => list))
          if (t.wonOn != null &&
              !t.wonOn!.isBefore(since) &&
              t.shape != TrophyShape.medaglia &&
              t.shape != TrophyShape.stella)
            t,
      ]..sort((a, b) => b.wonOn!.compareTo(a.wonOn!));
    });

/// Sul profilo: i trofei vinti con il club. Senza trofei (o se non arrivano) non c'è.
class WonTrophies extends ConsumerWidget {
  const WonTrophies({super.key, required this.joinedAt});
  final DateTime joinedAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final list = ref
        .watch(trophiesSinceProvider(DateUtils.dateOnly(joinedAt)))
        .value;
    if (list == null || list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'TROFEI CON IL CLUB · ${list.length}',
            style: const TextStyle(
              fontFamily: sportFont,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              letterSpacing: .9,
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.all(8),
            child: LayoutBuilder(
              builder: (context, box) {
                final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
                final perRow = large
                    ? 2
                    : (box.maxWidth / 110).floor().clamp(3, 6);
                return Wrap(
                  children: [
                    for (final t in list)
                      SizedBox(
                        width: (box.maxWidth / perRow).floorToDouble(),
                        child: MergeSemantics(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () =>
                                showTrophyDetails(context, t, canEdit: false),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 10,
                              ),
                              child: Column(
                                children: [
                                  SizedBox.square(
                                    dimension: 72,
                                    child: TrophyVisual(trophy: t),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    t.name,
                                    textAlign: TextAlign.center,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      height: 1.2,
                                      color: p.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
