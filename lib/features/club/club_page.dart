import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart';
import '../../shared/big_text.dart';
import '../../shared/club_links.dart';
import '../../shared/club_links_editor.dart';
import '../../shared/column_sides.dart';
import '../../shared/scene.dart';
import '../../shared/sections.dart';
import '../../shared/ui.dart';
import '../direttivo/direttivo_todo.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'club_tiles.dart';

/// Il Club: lo stemma davanti allo stadio, la Sala Direttivo per chi ne fa parte, tutte
/// le sezioni del club a un tocco (con la loro scena), i Tornei e i contatti social.
class ClubPage extends ConsumerWidget {
  const ClubPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final me = ref.watch(profileProvider).value;
    final members = ref.watch(rosaProvider).value ?? const <Member>[];
    final count = members
        .where((m) => m.active && m.role != ClubRole.pending)
        .length;
    final links = ref.watch(clubLinksProvider);
    final isDirettivo = me?.isDirettivo ?? false;

    return ListView(
      clipBehavior: ColumnSides.clipOf(context),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        _ClubHeader(title: clubTitleFor(me), members: count),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Per chi ne fa parte la Sala Direttivo viene prima di tutto.
              if (isDirettivo) ...[
                Semantics(
                  container: true,
                  button: true,
                  child: const _DirettivoBar(),
                ),
                const SizedBox(height: 14),
              ],
              GridView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  // Due o quattro: le otto tessere riempiono sempre le righe.
                  crossAxisCount: MediaQuery.sizeOf(context).width >= 712
                      ? 4
                      : 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  // Altezza fissa che cresce con la dimensione del testo scelta sul
                  // telefono.
                  mainAxisExtent: 98 + ClubTile.textScalerOf(context).scale(54),
                ),
                children: [
                  for (final s in clubSections)
                    ClubTile(
                      title: s.title,
                      subtitle: s.subtitle ?? '',
                      scene: _scenes[s.path],
                      art: switch (s.path) {
                        '/rosa' => const RosaFan(),
                        '/carte-speciali' => const SpecialFan(),
                        _ => null,
                      },
                      onTap: () => context.push(s.path),
                    ),
                  ClubTile(
                    title: 'Tornei',
                    subtitle: 'Classifiche e partite',
                    scene: Scene.tornei,
                    onTap: () => context.go('/partite?scheda=tornei'),
                  ),
                ],
              ),
              if ((links.value?.isNotEmpty ?? false) || isDirettivo) ...[
                const SizedBox(height: 22),
                Semantics(
                  container: true,
                  child: SectionLabel(
                    'Seguici',
                    trailing: isDirettivo && links.hasValue
                        ? IconButton(
                            tooltip: 'Modifica contatti',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(Icons.edit_rounded, color: p.accentText),
                            onPressed: () =>
                                Navigator.of(context, rootNavigator: true).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => ClubLinksEditorPage(
                                      initial: links.requireValue,
                                    ),
                                  ),
                                ),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final l in links.value ?? const <ClubLink>[])
                      ActionChip(
                        avatar: Icon(
                          l.kind.icon,
                          size: 18,
                          color: p.accentText,
                        ),
                        label: Text(l.kind.label),
                        onPressed: () => _open(context, l.url),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// La scena di ogni sezione (Rosa e Carte speciali mostrano le carte vere).
  static const _scenes = {
    '/tattiche': Scene.tattiche,
    '/mondo': Scene.mondo,
    '/albo-doro': Scene.alboDoro,
    '/regolamento': Scene.regolamento,
    '/musica': Scene.musica,
  };

  Future<void> _open(BuildContext context, String url) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final uri = Uri.parse(url);
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw const AppError('Link non apribile');
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(friendlyError(e, action: 'Link non apribile'))),
      );
    }
  }
}

/// La testata del Club: lo stemma davanti allo stadio, il nome e quanti siamo.
class _ClubHeader extends StatelessWidget {
  const _ClubHeader({required this.title, required this.members});
  final String title;
  final int members;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        left: -ColumnSides.of(context),
        right: -ColumnSides.of(context),
        child: StadiumBackdrop(
          fadeInto: context.pal.bg,
          fadeFrom: .66,
          alignment: const Alignment(0, .2),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 40),
        child: Row(
          children: [
            Image.asset('assets/images/stemma_256.png', height: 92),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    // Più grande di così "MILANAC" si spezzerebbe a metà.
                    textScaler: MediaQuery.textScalerOf(context)
                        .clamp(maxScaleFactor: 1.6),
                    style: const TextStyle(
                      fontFamily: sportFont,
                      fontWeight: FontWeight.w700,
                      fontSize: 24,
                      height: 1.2,
                      letterSpacing: 1,
                      color: HeroText.accent,
                      shadows: [Shadow(blurRadius: 14, color: Colors.black)],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    members == 0
                        ? 'Fondato nel 2025'
                        : 'Fondato nel 2025 · $members tesserati',
                    style: const TextStyle(
                      color: HeroText.primary,
                      fontSize: 15,
                      shadows: [Shadow(blurRadius: 10, color: Colors.black)],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// L'ingresso della Sala Direttivo, in oro pieno, con le cose da fare oggi.
class _DirettivoBar extends ConsumerWidget {
  const _DirettivoBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todo = ref.watch(direttivoTodoProvider);
    return Material(
      color: MilanacColors.gold,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/direttivo'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              // Con il testo grande lo spazio serve alle parole: "Capodanno" si spezzava.
              if (!hasBigText(context)) ...[
                const SizedBox(
                  width: 44,
                  height: 44,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: MilanacColors.ink,
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                    ),
                    child: Icon(
                      Icons.admin_panel_settings_rounded,
                      color: MilanacColors.goldLight,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sala Direttivo',
                      style: TextStyle(
                        color: MilanacColors.ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      todo.summary,
                      style: const TextStyle(
                        color: Color(0xFF3A2E0A),
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              if (todo.open > 0)
                Semantics(
                  label: '${todo.open} cose da fare',
                  excludeSemantics: true,
                  child: Container(
                    // Cresce con il testo grande.
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: MilanacColors.ink,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Text(
                      '${todo.open}',
                      style: const TextStyle(
                        color: MilanacColors.goldLight,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              const Icon(Icons.chevron_right_rounded, color: MilanacColors.ink),
            ],
          ),
        ),
      ),
    );
  }
}
