import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/auth/profile.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart' show ContentWidth;
import '../../shared/async_view.dart';
import '../../shared/member_photo.dart';
import '../../shared/ui.dart';
import '../../shared/wide_layout.dart';
import '../carta/card_colors.dart';
import '../carta/carta_page.dart';
import '../carta/mini_card.dart';
import '../carte/special_cards_repository.dart';
import '../risultati/result_ui.dart';
import 'member.dart';
import 'rosa_header.dart';
import 'rosa_repository.dart';

/// Come si guarda la rosa: mini carte (predefinita) o elenco.
enum RosaView { carte, elenco }

/// La vista scelta: la cambia [RosaViewButton] nella barra in alto e resta finché
/// l'app è aperta.
final rosaViewProvider = NotifierProvider<RosaViewNotifier, RosaView>(
  RosaViewNotifier.new,
);

class RosaViewNotifier extends Notifier<RosaView> {
  @override
  RosaView build() => RosaView.carte;

  void set(RosaView view) => state = view;

  void toggle() =>
      state = state == RosaView.carte ? RosaView.elenco : RosaView.carte;
}

/// "Mostra come elenco" / "Mostra come carte": l'azione della Rosa nella barra in alto.
class RosaViewButton extends ConsumerWidget {
  const RosaViewButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asCards = ref.watch(rosaViewProvider) == RosaView.carte;
    return IconButton(
      tooltip: asCards ? 'Mostra come elenco' : 'Mostra come carte',
      icon: Icon(asCards ? Icons.view_list_rounded : Icons.grid_view_rounded),
      onPressed: () => ref.read(rosaViewProvider.notifier).toggle(),
    );
  }
}

class RosaPage extends ConsumerStatefulWidget {
  const RosaPage({super.key});

  /// Larghezza massima della griglia di carte sugli schermi larghi.
  static const cardsWidth = 1080.0;

  @override
  ConsumerState<RosaPage> createState() => _RosaPageState();
}

class _RosaPageState extends ConsumerState<RosaPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  String _query = '';

  /// Il campo di ricerca è aperto (sui telefoni prende il posto delle squadre).
  bool _searching = false;

  /// Squadra mostrata (null = tutte) e reparto (null = tutti).
  Team? _team;
  String? _reparto;

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      final q = _search.text.trim().toLowerCase();
      if (q != _query) setState(() => _query = q);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Apre o chiude la ricerca sui telefoni: i risultati partono dall'alto.
  void _setSearching(bool on) {
    _search.clear();
    setState(() => _searching = on);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Ricerca per nome sulla carta, nome e cognome o gamertag; filtri per squadra e
  /// reparto.
  bool _matches(Member m) {
    if (!m.inTeam(_team)) return false;
    final reparto = _reparto;
    if (reparto != null && repartoOf(m.fieldPosition) != reparto) {
      return false;
    }
    if (_query.isEmpty) return true;
    final text = [
      m.displayName,
      m.fullName,
      m.gamertag ?? '',
    ].join(' ').toLowerCase();
    return text.contains(_query);
  }

  @override
  Widget build(BuildContext context) {
    final rosa = ref.watch(rosaProvider);
    final asCards = ref.watch(rosaViewProvider) == RosaView.carte;
    final special = ref.watch(activeSpecialCardsProvider);
    final wide = isWideLayout(context);
    final p = context.pal;

    return AsyncView(
      value: rosa,
      onRetry: () => ref.invalidate(rosaProvider),
      action: 'Caricamento della rosa non riuscito',
      data: (all) {
        final members = all
            .where((m) => m.active && m.role != ClubRole.pending)
            .toList();
        final shown = members.where(_matches).toList();
        return LayoutBuilder(
          builder: (context, box) {
            // La testata va da un bordo all'altro. Sugli schermi larghi le carte usano
            // lo spazio in più, l'elenco resta una colonna leggibile.
            final column = asCards
                ? RosaPage.cardsWidth
                : ContentWidth.maxWidth;
            final side = math.max(16.0, (box.maxWidth - column) / 2 + 16);
            return CustomScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                // Mentre si cerca dal telefono la testata lascia il posto ai risultati.
                if (wide || !_searching)
                  SliverToBoxAdapter(
                    child: RosaHeader(
                      members: members.where((m) => m.inTeam(_team)).toList(),
                      special: special,
                      team: _team,
                      reparto: _reparto,
                      onReparto: (r) => setState(() => _reparto = r),
                      side: side,
                    ),
                  ),
                // Squadre e ricerca restano in alto mentre la rosa scorre.
                PinnedHeaderSliver(
                  child: ColoredBox(
                    color: p.bg,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(side, 10, side, 6),
                      child: _filters(members, wide),
                    ),
                  ),
                ),
                if (shown.isEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 10, side, 0),
                    sliver: SliverToBoxAdapter(
                      child: AppCard(
                        child: Text(
                          'Nessun membro corrisponde ai filtri.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 15, color: p.textMuted),
                        ),
                      ),
                    ),
                  )
                else if (asCards)
                  ..._showcase(shown, special, side, box.maxWidth - 2 * side)
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 10, side, 0),
                    sliver: SliverList.list(children: _list(shown)),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
              ],
            );
          },
        );
      },
    );
  }

  /// Le squadre in una riga da scorrere e la ricerca: sul computer il campo è sempre
  /// aperto, sui telefoni si apre con la lente al posto delle squadre.
  Widget _filters(List<Member> members, bool wide) {
    int count(Team? t) => members.where((m) => m.inTeam(t)).length;
    final field = TextField(
      controller: _search,
      autofocus: !wide,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 16),
      decoration: InputDecoration(
        hintText: 'Nome, cognome o gamertag',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: wide && _query.isEmpty
            ? null
            : IconButton(
                tooltip: wide ? 'Cancella' : 'Chiudi la ricerca',
                icon: const Icon(Icons.close_rounded),
                onPressed: wide ? _search.clear : () => _setSearching(false),
              ),
      ),
    );
    if (_searching && !wide) return field;
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 6,
              children: [
                for (final t in [null, ...Team.values])
                  FilterPill(
                    label:
                        '${t == null ? 'Tutte' : teamPillLabel(t)} · ${count(t)}',
                    selected: _team == t,
                    onTap: () => setState(() {
                      _team = t;
                      // Un reparto che in questa squadra non c'è non resta scelto.
                      final inTeam = members.where((m) => m.inTeam(t));
                      if (_reparto case final r?
                          when membersIn(inTeam, r).isEmpty) {
                        _reparto = null;
                      }
                    }),
                  ),
              ],
            ),
          ),
        ),
        if (wide)
          SizedBox(width: 320, child: field)
        else
          IconButton(
            tooltip: 'Cerca nella rosa',
            style: IconButton.styleFrom(
              fixedSize: const Size.square(40),
              side: BorderSide(color: context.pal.borderStrong),
            ),
            icon: const Icon(Icons.search_rounded, size: 22),
            onPressed: () => _setSearching(true),
          ),
      ],
    );
  }

  /// La vetrina: un reparto alla volta, le carte più forti prima.
  List<Widget> _showcase(
    List<Member> shown,
    Map<String, SpecialCard> special,
    double side,
    double width,
  ) {
    int overall(Member m) => overallWith(m.overall, special[m.id]) ?? 0;
    return [
      for (final MapEntry(key: r, value: name) in {
        ...rosaReparti,
        '–': 'Senza ruolo',
      }.entries)
        if (membersIn(shown, r) case final list when list.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 14, side, 10),
            sliver: SliverToBoxAdapter(
              child: _RepartoTitle(name: name, count: list.length),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 0, side, 12),
            sliver: MiniCardGrid(
              members: list..sort((a, b) => overall(b).compareTo(overall(a))),
              width: width,
              onTap: (m) => openPlayerCard(context, m.id),
            ),
          ),
        ],
    ];
  }

  /// Elenco classico: prima il Direttivo, poi i giocatori.
  List<Widget> _list(List<Member> shown) {
    final groups = [
      (
        'Direttivo',
        [
          for (final m in shown)
            if (m.role == ClubRole.direttivo) m,
        ],
      ),
      (
        'Giocatori',
        [
          for (final m in shown)
            if (m.role == ClubRole.giocatore) m,
        ],
      ),
    ];
    return [
      for (final (title, list) in groups)
        if (list.isNotEmpty) ...[
          SectionLabel(title),
          const SizedBox(height: 8),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, m) in list.indexed) ...[
                  if (i > 0) const Divider(indent: 72, endIndent: 16),
                  _MemberRow(member: m),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
    ];
  }
}

/// Il nome di un reparto nella vetrina, con un filo d'oro che lo stacca dal precedente.
class _RepartoTitle extends StatelessWidget {
  const _RepartoTitle({required this.name, required this.count});
  final String name;
  final int count;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Semantics(
      header: true,
      label: '$name, ${count == 1 ? '1 giocatore' : '$count giocatori'}',
      excludeSemantics: true,
      child: Row(
        children: [
          Text(
            name.toUpperCase(),
            style: TextStyle(
              fontFamily: sportFont,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              letterSpacing: .6,
              color: p.text,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 1.2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [p.accentText, p.accentText.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: p.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Riga dell'elenco: foto, nome, gamertag e data d'ingresso, squadre, ruolo e numero.
class _MemberRow extends ConsumerWidget {
  const _MemberRow({required this.member});
  final Member member;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final joined = DateFormat('d MMM yyyy', 'it').format(member.joinedAt);
    final special = ref.watch(activeSpecialCardProvider(member.id));
    return InkWell(
      onTap: () => openPlayerCard(context, member.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            MemberAvatar(member: member),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    [
                      if (member.gamertag != null) member.gamertag!,
                      'dal $joined',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: p.textMuted),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final t in Team.values)
                        if (member.teams.contains(t)) TeamBadge(t, small: true),
                      if (special != null)
                        Icon(
                          special.kind.icon,
                          size: 16,
                          color: CardColors.ink(p, isBlue: special.isBlue),
                          semanticLabel: special.kind.label,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (member.fieldPosition != null)
                  Text(
                    member.fieldPosition!,
                    style: TextStyle(
                      fontFamily: sportFont,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                if (member.shirtNumber != null)
                  Text(
                    '${member.shirtNumber}',
                    style: TextStyle(
                      fontFamily: sportFont,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: p.accentText,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
