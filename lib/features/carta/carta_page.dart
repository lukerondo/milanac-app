import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/local_flags.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart' show ContentWidth;
import '../../shared/async_view.dart';
import '../../shared/gold_loader.dart';
import '../../shared/member_photo.dart';
import '../../shared/stage.dart';
import '../../shared/ui.dart';
import '../albo_doro/won_trophies.dart';
import '../carte/carte_speciali_page.dart' show openSpecialCards;
import '../carte/special_cards_repository.dart';
import '../foto/photo_upload.dart';
import '../moderazione/report_sheet.dart' show MemberSafetyMenu;
import '../presenze/attendance_repository.dart';
import '../risultati/matches_repository.dart';
import '../risultati/result_ui.dart';
import '../rosa/member.dart';
import '../rosa/member_editor.dart';
import '../rosa/rosa_repository.dart';
import '../traguardi/achievements_view.dart';
import '../walkout/walkout_page.dart';
import 'card_back.dart';
import 'card_colors.dart';
import 'card_editor.dart';
import 'card_stats.dart';
import 'club_numbers.dart';
import 'fut_card.dart';
import 'fut_card_skin.dart';
import 'live_card.dart';
import 'mini_card.dart' show cardHeroTag;
import 'playstyle_ui.dart';

export 'card_editor.dart' show showCardEditor;

/// Statistiche della carta di un membro (presenze degli ultimi 60 giorni e partite).
final cardStatsProvider = Provider.family<CardStats?, String>((ref, id) {
  final members = ref.watch(rosaProvider).value;
  final member = members?.where((m) => m.id == id).firstOrNull;
  if (members == null || member == null) return null;
  return CardStats.of(
    member,
    attendance: ref.watch(attendanceProvider).value ?? const [],
    matches: ref.watch(matchesProvider).value ?? const [],
    roster: members,
    now: ref.watch(clockProvider)(),
  );
});

/// Il contenuto del tuo profilo (pagina "Il tuo profilo"): la tua carta, i dati e i
/// traguardi.
class MyCardPage extends ConsumerWidget {
  const MyCardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider).value;
    if (me == null) return const Center(child: GoldLoader());
    return PlayerCardView(memberId: me.id);
  }
}

/// Apre la carta di un compagno a schermo intero.
void openPlayerCard(BuildContext context, String memberId) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute(builder: (_) => PlayerCardPage(memberId: memberId)));

/// Carta di un compagno, aperta dalla Rosa: come il profilo, con la barra scura che
/// continua nel palco della carta.
class PlayerCardPage extends StatelessWidget {
  const PlayerCardPage({super.key, required this.memberId});
  final String memberId;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: MilanacColors.black,
      title: const Text('CARTA GIOCATORE'),
      actions: [MemberSafetyMenu(memberId: memberId)],
      flexibleSpace: const Align(
        alignment: Alignment.topCenter,
        child: GoldRule(),
      ),
    ),
    body: PlayerCardView(memberId: memberId),
  );
}

class PlayerCardView extends ConsumerStatefulWidget {
  const PlayerCardView({super.key, required this.memberId});
  final String memberId;

  @override
  ConsumerState<PlayerCardView> createState() => _PlayerCardViewState();
}

class _PlayerCardViewState extends ConsumerState<PlayerCardView> {
  final _cardKey = GlobalKey();
  bool _sharing = false;

  /// La carta è girata sul retro (i numeri nel club).
  bool _back = false;

  /// "Tocca la carta per girarla": solo le prime volte, poi si sa.
  bool _hint = false;

  @override
  void initState() {
    super.initState();
    _countOpening();
  }

  Future<void> _countOpening() async {
    const key = 'carta.aperture', times = 3;
    final flags = ref.read(localFlagsProvider);
    final opened = int.tryParse(await flags.getString(key) ?? '') ?? 0;
    if (opened >= times) return;
    await flags.setString(key, '${opened + 1}');
    if (mounted) setState(() => _hint = true);
  }

  Future<void> _share(Member m) async {
    setState(() => _sharing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      // La foto deve essere già sulla carta, non ancora in arrivo.
      final path = m.avatarPath;
      if (path != null) {
        // Al massimo qualche secondo: senza rete si condivide con la sagoma.
        try {
          final bytes = await ref
              .read(photoBytesProvider(path).future)
              .timeout(const Duration(seconds: 5));
          if (bytes != null && mounted) {
            // Anche decodificata: la stessa immagine (stessa misura) della carta.
            final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
            await precacheImage(
              ResizeImage(
                MemoryImage(bytes),
                width: (FutCard.photoRect.width * dpr * 2).ceil(),
              ),
              context,
            ).timeout(const Duration(seconds: 3));
          }
        } catch (_) {}
        if (!mounted) return;
        await WidgetsBinding.instance.endOfFrame;
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      // Pagina chiusa nel frattempo: niente da condividere (e nessun errore).
      if (!mounted) return;
      final boundary =
          _cardKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(png!.buffer.asUint8List(), mimeType: 'image/png'),
          ],
          fileNameOverrides: ['carta_${m.displayName.split(' ').last}.png'],
          text: 'La carta di ${m.displayName} · MILANAC Pro Club',
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(friendlyError(e, action: 'Condivisione non riuscita')),
        ),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _walkout(Member member, CardStats stats, SpecialCard? special) {
    final mine = ref.read(profileProvider).value?.id == member.id;
    final match = special == null
        ? null
        : ref
              .read(matchesProvider)
              .value
              ?.where((m) => m.id == special.matchId)
              .firstOrNull;
    showWalkout(
      context,
      member: member,
      stats: stats,
      special: special?.kind,
      bonus: special?.bonus ?? 0,
      caption: special == null
          ? null
          : specialCardCaption(
              special,
              match: match,
              name: mine ? null : member.displayName,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rosa = ref.watch(rosaProvider);
    final member = rosa.value
        ?.where((m) => m.id == widget.memberId)
        .firstOrNull;
    final stats = ref.watch(cardStatsProvider(widget.memberId));
    if (member == null || stats == null) {
      // Lo spinner mentre la rosa carica, poi l'errore con "Riprova" o
      // "non trovato" (prima lo spinner girava per sempre).
      if (rosa.hasError && (!rosa.isLoading || rosa.retrying)) {
        return ErrorRetry(
          message: friendlyError(
            rosa.error!,
            action: 'Caricamento non riuscito',
          ),
          onRetry: () => ref.invalidate(rosaProvider),
        );
      }
      if (rosa.isLoading) {
        return const Center(child: GoldLoader());
      }
      return ErrorRetry(
        message: 'Giocatore non trovato.',
        onRetry: () => ref.invalidate(rosaProvider),
      );
    }
    final me = ref.watch(profileProvider).value;
    // La carta speciale della settimana (se c'è) sostituisce quella normale.
    final special = ref.watch(activeSpecialCardProvider(member.id));
    final isMine = me?.id == member.id;
    final isDirettivo = me?.isDirettivo ?? false;
    final now = ref.watch(clockProvider)();

    return LayoutBuilder(
      builder: (context, box) {
        // Il palco va da un bordo all'altro; il resto è una colonna leggibile al centro.
        final side = math.max(16.0, (box.maxWidth - ContentWidth.maxWidth) / 2);
        // Non una ListView: la carta, scorsa via, sparirebbe, e "Condividi" sta in fondo.
        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CardStage(
                color: special?.isBlue ?? false
                    ? CardColors.blueRing
                    : MilanacColors.gold,
                card: _card(member, stats, special, isMine: isMine),
                under: [
                  if (special != null) _SpecialLine(card: special, now: now),
                  if (_hint || _back)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      // La testata è sempre scura.
                      child: Text(
                        _back
                            ? 'Tocca la carta per tornare al davanti'
                            : 'Tocca la carta per girarla',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppPalette.dark.textMuted,
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    // La testata è sempre scura: bordo e scritta d'oro anche nel chiaro.
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      foregroundColor: MilanacColors.goldLight,
                      backgroundColor: MilanacColors.black.withValues(
                        alpha: .5,
                      ),
                      side: BorderSide(
                        color: AppPalette.dark.chipBorder,
                        width: 1.5,
                      ),
                      textStyle: const TextStyle(
                        fontFamily: bodyFont,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: () => _walkout(member, stats, special),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(
                      isMine ? 'Rivedi il walkout' : 'Guarda il walkout',
                    ),
                  ),
                ],
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(side, 16, side, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isMine) ..._toComplete(member),
                    const _SectionTitle('STATISTICHE'),
                    ClubNumbers(stats: stats),
                    const SizedBox(height: 8),
                    Text(
                      'Presenze, puntualità e serate degli ultimi 60 giorni; gol e '
                      'vittorie delle partite delle ${isMine ? 'tue' : 'sue'} '
                      'squadre.',
                      style: TextStyle(
                        fontSize: 13,
                        color: context.pal.textMuted,
                      ),
                    ),
                    const SizedBox(height: 24),
                    AchievementsGrid(memberId: member.id),
                    WonTrophies(joinedAt: member.joinedAt),
                    const SizedBox(height: 24),
                    _ActionsCard(
                      actions: [
                        if (isMine || isDirettivo)
                          (
                            Icons.edit_rounded,
                            isMine ? 'Modifica la mia carta' : 'Modifica carta',
                            'Ruolo, statistiche, archetipo e PlayStyle',
                            () => showCardEditor(context, member),
                          ),
                        if (isMine)
                          (
                            Icons.photo_camera_rounded,
                            member.avatarPath == null
                                ? 'Carica la tua foto'
                                : 'Cambia la foto',
                            'Dalla galleria, inquadrata sulla carta',
                            () => changeMemberPhoto(
                              context,
                              ref,
                              memberId: member.id,
                              previous: member.avatarPath,
                            ),
                          ),
                        (
                          Icons.ios_share_rounded,
                          'Condividi la carta',
                          "Come immagine, nelle chat o sui social",
                          _sharing ? null : () => _share(member),
                        ),
                        if (isDirettivo && !isMine)
                          (
                            Icons.manage_accounts_rounded,
                            'Dati del membro',
                            'Squadre, ruolo nel club, gamertag',
                            () => showMemberEditor(context, member),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ArchetypeCard(
                      playStyle: member.playStyle,
                      codes: member.playStyles,
                    ),
                    _InfoCard(member: member),
                  ],
                ),
              ),
              // Ognuno si ridisegna da solo: il riflesso della carta non rifà tutta la pagina.
            ].map((part) => RepaintBoundary(child: part)).toList(),
          ),
        );
      },
    );
  }

  /// La carta che si gira, viva (riflessi, inclinazione, brillii). I riflessi e l'invito
  /// alla foto stanno fuori dall'immagine condivisa, che resta la carta pulita.
  Widget _card(
    Member member,
    CardStats stats,
    SpecialCard? special, {
    required bool isMine,
  }) => LiveCard(
    special: special?.kind,
    padding: const EdgeInsets.all(8),
    child: Stack(
      children: [
        RepaintBoundary(
          key: _cardKey,
          child: Padding(
            // Margine per l'alone nell'immagine condivisa.
            padding: const EdgeInsets.all(8),
            // Dalla Rosa arriva in volo la mini carta.
            child: Hero(
              tag: cardHeroTag(member.id),
              child: Material(
                type: MaterialType.transparency,
                // Un tocco la gira: dietro, i numeri nel club.
                child: FlipCard(
                  onFlip: (back) => setState(() => _back = back),
                  front: FutCard(
                    member: member,
                    special: special?.kind,
                    bonus: special?.bonus ?? 0,
                  ),
                  back: FutCardNumbers(
                    skin: CardSkin.of(special?.kind, member.overall),
                    name: member.displayName,
                    stats: stats,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (isMine && member.avatarPath == null && !_back)
          Positioned(
            // A destra della colonna di overall e PlayStyle+, sopra il nome.
            left: 8 + 74,
            width: FutCard.photoRect.right - 74,
            top: 8 + 150,
            child: Center(
              child: _UploadPhotoChip(
                onTap: () =>
                    changeMemberPhoto(context, ref, memberId: member.id),
              ),
            ),
          ),
      ],
    ),
  );

  /// Sulla propria carta, quello che manca: le statistiche da copiare dal gioco e
  /// l'overall, che assegna il Direttivo.
  List<Widget> _toComplete(Member member) {
    final p = context.pal;
    final missing = !member.futStats.hasAnyFor(member.fieldPosition);
    if (!missing && member.overall != null) return const [];
    return [
      AppCard(
        important: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                if (missing)
                  'Sulla carta mancano le statistiche: copiale dal tuo Pro.',
                if (member.overall == null)
                  'L\'overall lo assegna il Direttivo.',
              ].join(' '),
              style: TextStyle(fontSize: 15, color: p.textSecondary),
            ),
            if (missing) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => showCardEditor(context, member),
                child: const Text('Completa la carta'),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 20),
    ];
  }
}

/// La carta sul palco: lo stadio in penombra, i riflettori e la pedana. Sotto, quello che
/// si può farne. Scuro in tutti e due i temi, come la carta.
class _CardStage extends StatelessWidget {
  const _CardStage({
    required this.color,
    required this.card,
    required this.under,
  });

  /// Colore della luce: blu per la blu elettrico, oro per le altre.
  final Color color;
  final Widget card;
  final List<Widget> under;

  static const _size = Size(FutCard.width, FutCard.height);

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(child: StageBackdrop()),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
        child: Column(
          children: [
            SizedBox(
              width: double.infinity,
              height: _size.height + 24,
              child: CustomPaint(
                painter: StageLightPainter(
                  color: color,
                  object: _size,
                  rise: 40,
                ),
                child: Center(
                  child: SizedBox(width: _size.width + 16, child: card),
                ),
              ),
            ),
            const SizedBox(height: 26),
            ...under,
          ],
        ),
      ),
      const Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: GoldFadeLine(color: MilanacColors.goldDeep),
      ),
    ],
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: sportFont,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: .9,
        ),
      ),
    ),
  );
}

/// Sotto la carta: "Carta della settimana · scade tra 5 giorni" (porta alle Carte
/// speciali).
class _SpecialLine extends StatelessWidget {
  const _SpecialLine({required this.card, required this.now});
  final SpecialCard card;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final what = card.isBlue ? 'Blu elettrico' : 'Carta della settimana';
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => openSpecialCards(context),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(
            widthFactor: 1,
            child: Text(
              '$what · scade ${relativeDay(card.endsAt, now)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: card.isBlue ? CardColors.blueText : CardColors.goldText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Gamertag, ruolo nel club, data d'ingresso e motto, una riga ciascuno.
class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.member});
  final Member member;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final direttivo = member.direttivoLabel;
    final rows = [
      ('Gamertag', member.gamertag ?? '–'),
      if (member.platform != null) ('Piattaforma', member.platform!.label),
      if (member.shirtNumber != null) ('Numero', '${member.shirtNumber}'),
      (
        'Squadre',
        [
          for (final t in Team.values)
            if (member.teams.contains(t)) t.label,
        ].join(' · '),
      ),
      (
        'Ruolo nel club',
        direttivo.isEmpty
            ? member.roleLabel
            : '${member.roleLabel} · $direttivo',
      ),
      ('Nel club dal', DateFormat('d MMMM yyyy', 'it').format(member.joinedAt)),
      if (member.motto != null && member.motto!.trim().isNotEmpty)
        ('Motto', member.motto!.trim()),
    ];
    // Con il testo grande il valore va sotto: di fianco si spezzerebbe a metà parola.
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    Widget row(String label, String value) {
      final name = Text(
        label,
        style: TextStyle(fontSize: 15, color: p.textMuted),
      );
      final data = Text(
        value,
        textAlign: large ? null : TextAlign.right,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      );
      return large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, data],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                name,
                const SizedBox(width: 12),
                Expanded(child: data),
              ],
            );
    }

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (label, value)) in rows.indexed) ...[
            if (i > 0) const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: row(label, value),
            ),
          ],
        ],
      ),
    );
  }
}

/// Le azioni sulla carta: modificarla, condividerla, i dati del membro.
class _ActionsCard extends StatelessWidget {
  const _ActionsCard({required this.actions});
  final List<(IconData, String, String, VoidCallback?)> actions;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, (icon, title, subtitle, onTap))
              in actions.indexed) ...[
            if (i > 0) const Divider(indent: 68, endIndent: 16),
            InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    IconTile(icon),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            subtitle,
                            style: TextStyle(fontSize: 14, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: p.textMuted),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Carica la tua foto" sulla propria carta senza foto.
class _UploadPhotoChip extends StatelessWidget {
  const _UploadPhotoChip({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black.withValues(alpha: .72),
    shape: const StadiumBorder(
      side: BorderSide(color: MilanacColors.goldLight, width: 1.2),
    ),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        // Dentro il riquadro della foto: con il testo grande si rimpicciolisce.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.add_a_photo_rounded,
                size: 16,
                color: MilanacColors.goldLight,
              ),
              SizedBox(width: 6),
              Text(
                'Carica la tua foto',
                style: TextStyle(
                  fontFamily: bodyFont,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: MilanacColors.goldLight,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
