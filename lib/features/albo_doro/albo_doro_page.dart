import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/providers.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../shared/async_view.dart';
import '../../shared/gold_loader.dart';
import '../../shared/shelf.dart';
import '../../shared/ui.dart';
import '../carta/card_colors.dart';
import '../risultati/result_ui.dart' show ClubCrest;
import 'trophies_repository.dart';
import 'trophy.dart';
import 'trophy_editor.dart';
import 'trophy_shape_painter.dart';

/// Albo d'oro: le stagioni in alto, il numero di trofei e la bacheca della stagione
/// scelta.
class AlboDoroPage extends ConsumerStatefulWidget {
  const AlboDoroPage({super.key});

  @override
  ConsumerState<AlboDoroPage> createState() => _AlboDoroPageState();
}

class _AlboDoroPageState extends ConsumerState<AlboDoroPage> {
  String? _seasonId;

  Future<void> _add(Season? current) async {
    final savedSeason = await showTrophyEditor(
      context,
      seasonLabel: current?.label,
    );
    if (savedSeason != null && mounted) {
      setState(() => _seasonId = savedSeason);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDirettivo = ref.watch(profileProvider).value?.isDirettivo ?? false;
    final seasons = ref.watch(seasonsProvider);
    final list = seasons.value;
    if (list == null) {
      return AsyncView(
        value: seasons,
        onRetry: () => ref.invalidate(seasonsProvider),
        data: (_) => const SizedBox.shrink(),
      );
    }
    // Le stagioni dalla più vecchia alla più recente; si parte da quella in corso.
    final ordered = List.of(list)..sort((a, b) => a.label.compareTo(b.label));
    final current = currentSeasonLabel();
    final selected = ordered.isEmpty
        ? null
        : ordered.where((s) => s.id == _seasonId).firstOrNull ??
              ordered.where((s) => s.label == current).firstOrNull ??
              ordered.last;
    final add = isDirettivo ? () => _add(selected) : null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (ordered.length > 1) ...[
          _SeasonPicker(
            seasons: ordered,
            selected: selected!,
            onChanged: (s) => setState(() => _seasonId = s.id),
          ),
          const SizedBox(height: 16),
        ],
        if (selected == null)
          _EmptyCase(text: 'Il primo trofeo del club va qui.', onAdd: add)
        else
          _SeasonTrophies(season: selected, onAdd: add),
      ],
    );
  }
}

/// Le stagioni: a schede come la tavola, a pillole se sono tante.
class _SeasonPicker extends StatelessWidget {
  const _SeasonPicker({
    required this.seasons,
    required this.selected,
    required this.onChanged,
  });
  final List<Season> seasons;
  final Season selected;
  final ValueChanged<Season> onChanged;

  @override
  Widget build(BuildContext context) {
    if (seasons.length <= 3) {
      return SegmentedTabs(
        labels: [for (final s in seasons) s.label],
        selected: seasons.indexOf(selected),
        onSelected: (i) => onChanged(seasons[i]),
      );
    }
    return SizedBox(
      // Alta quanto i filtri, che crescono con il testo del telefono.
      height: math.max(
        36,
        MediaQuery.textScalerOf(context).scale(14) * 1.3 + 10,
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        children: [
          for (final s in seasons.reversed) ...[
            FilterPill(
              label: s.label,
              selected: s.id == selected.id,
              onTap: () => onChanged(s),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// La bacheca senza trofei: le sagome di quelli da vincere sul ripiano illuminato.
class _EmptyCase extends StatelessWidget {
  const _EmptyCase({required this.text, this.onAdd});
  final String text;

  /// Solo per il Direttivo.
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) => ShelfCase(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ExcludeSemantics(
          child: Shelf(
            gap: 0,
            objects: [
              _Ghost(TrophyShape.scudetto, 60),
              _Ghost(TrophyShape.coppa, 92),
              _Ghost(TrophyShape.targa, 60),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Bacheca ancora vuota',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: sportFont,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .4,
                  color: HeroText.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: HeroText.secondary),
              ),
              if (onAdd != null) ...[
                const SizedBox(height: 16),
                FilledButton(
                  style: heroButtonStyle,
                  onPressed: onAdd,
                  child: const Text('Aggiungi un trofeo'),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// La sagoma in ombra di un trofeo.
class _Ghost extends StatelessWidget {
  const _Ghost(this.shape, this.size);
  final TrophyShape shape;
  final double size;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: _halo,
    child: Padding(
      padding: EdgeInsets.fromLTRB(size / 9, size / 4, size / 9, 0),
      child: ColorFiltered(
        colorFilter: const ColorFilter.mode(Color(0xFF1A160E), BlendMode.srcIn),
        child: CustomPaint(
          size: Size.square(size),
          painter: TrophyShapePainter(shape),
        ),
      ),
    ),
  );
}

/// L'alone dietro a ogni trofeo: stacca dal fondo anche le basi scure.
const _halo = BoxDecoration(
  gradient: RadialGradient(
    center: Alignment(0, .1),
    colors: [Color(0x66E8C96A), Color(0x33E8C96A), Color(0x00E8C96A)],
    stops: [0, .55, 1],
  ),
);

/// Il numero di trofei della stagione e la bacheca che li mostra.
class _SeasonTrophies extends ConsumerWidget {
  const _SeasonTrophies({required this.season, this.onAdd});
  final Season season;

  /// Solo per il Direttivo, che può anche modificare i trofei.
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trophies = ref.watch(trophiesProvider(season.id));
    // Trofei non arrivati: l'errore con "Riprova", non la bacheca vuota.
    if (!trophies.hasValue &&
        trophies.hasError &&
        (!trophies.isLoading || trophies.retrying)) {
      return ErrorRetry(
        message: friendlyError(
          trophies.error!,
          action: 'Caricamento non riuscito',
        ),
        onRetry: () => ref.invalidate(trophiesProvider(season.id)),
      );
    }
    final list = trophies.value;
    if (list == null) return const GoldBar();
    if (list.isEmpty) {
      return _EmptyCase(
        text: 'Il primo trofeo della stagione ${season.label} va qui.',
        onAdd: onAdd,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CountCard(count: list.length, season: season.label),
        const SizedBox(height: 14),
        _TrophyCase(trophies: list, canEdit: onAdd != null),
        if (onAdd != null) ...[
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: onAdd,
            child: const Text('Aggiungi un trofeo'),
          ),
        ],
      ],
    );
  }
}

/// "5 TROFEI nella stagione 2025/26", nero e oro con lo stemma (come una targa,
/// uguale nei due temi).
class _CountCard extends StatelessWidget {
  const _CountCard({required this.count, required this.season});
  final int count;
  final String season;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: CardColors.neroOro,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: CardColors.gold),
    ),
    child: Row(
      children: [
        Text(
          '$count',
          // Già grande: con il testo ingrandito toglierebbe il posto alle parole.
          textScaler: TextScaler.noScaling,
          style: const TextStyle(
            fontFamily: sportFont,
            fontSize: 64,
            fontWeight: FontWeight.w700,
            height: 1,
            color: CardColors.goldText,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  count == 1 ? 'TROFEO' : 'TROFEI',
                  style: const TextStyle(
                    fontFamily: sportFont,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                    color: CardColors.goldText,
                  ),
                ),
              ),
              Text(
                'nella stagione $season',
                style: const TextStyle(
                  fontSize: 15,
                  color: CardColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        const ClubCrest(),
      ],
    ),
  );
}

/// I trofei in piedi sui ripiani, con il nome sulla targhetta. Toccandone uno si aprono
/// i dettagli.
class _TrophyCase extends StatelessWidget {
  const _TrophyCase({required this.trophies, required this.canEdit});
  final List<Trophy> trophies;
  final bool canEdit;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) => ShelfCase(
    child: LayoutBuilder(
      builder: (context, box) {
        final room = box.maxWidth - 2 * Shelf.side;
        // Con il testo grande i nomi hanno bisogno di posto.
        final perRow = MediaQuery.textScalerOf(context).scale(1) > 1.2
            ? 2
            : (room / 96).floor().clamp(2, 5);
        final width = (room - (perRow - 1) * _gap) / perRow;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < trophies.length; i += perRow)
              Shelf(
                gap: _gap,
                objects: [
                  for (final t in trophies.skip(i).take(perRow))
                    _trophy(context, t, width),
                ],
                labels: [
                  for (final t in trophies.skip(i).take(perRow))
                    _label(context, t, width),
                ],
              ),
          ],
        );
      },
    ),
  );

  void _open(BuildContext context, Trophy t) =>
      showTrophyDetails(context, t, canEdit: canEdit);

  Widget _trophy(BuildContext context, Trophy t, double width) => Semantics(
    button: true,
    label: t.name,
    onTap: () => _open(context, t),
    excludeSemantics: true,
    child: InkWell(
      onTap: () => _open(context, t),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: width,
        height: 92,
        alignment: Alignment.bottomCenter,
        decoration: _halo,
        child: SizedBox.square(dimension: 76, child: TrophyVisual(trophy: t)),
      ),
    ),
  );

  /// Si può toccare anche il nome; per i lettori di schermo c'è già il trofeo.
  Widget _label(BuildContext context, Trophy t, double width) =>
      ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _open(context, t),
          child: SizedBox(
            width: width,
            child: Text(
              t.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.25,
                color: HeroText.primary,
              ),
            ),
          ),
        ),
      );
}

/// Immagine caricata dal Direttivo oppure forma disegnata.
class TrophyVisual extends ConsumerStatefulWidget {
  const TrophyVisual({super.key, required this.trophy});
  final Trophy trophy;

  @override
  ConsumerState<TrophyVisual> createState() => _TrophyVisualState();
}

class _TrophyVisualState extends ConsumerState<TrophyVisual> {
  /// L'URL rifiutato (di solito scaduto) si rigenera una volta sola.
  bool _renewed = false;

  @override
  Widget build(BuildContext context) {
    final trophy = widget.trophy;
    final drawn = CustomPaint(
      painter: TrophyShapePainter(trophy.shape),
      child: const SizedBox.expand(),
    );
    if (trophy.localBytes != null) {
      return Image.memory(trophy.localBytes!, fit: BoxFit.contain);
    }
    if (trophy.imagePath == null) return drawn;
    final url = ref.watch(trophyImageUrlProvider(trophy));
    return url.when(
      loading: () => drawn,
      error: (_, _) => drawn,
      data: (u) => Image.network(
        u,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) {
          if (!_renewed) {
            _renewed = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) ref.invalidate(trophyImageUrlProvider(trophy));
            });
          }
          return drawn;
        },
      ),
    );
  }
}
