import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/profile.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../shared/async_view.dart';
import '../../shared/editor_sheet.dart';
import '../../shared/gold_loader.dart';
import '../risultati/match.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'carte_speciali_page.dart';
import 'special_cards_repository.dart';

/// Il Direttivo assegna le carte nero/oro di una partita: un giocatore per reparto
/// con il bonus (+1…+5). Chi ha già la blu elettrico per quella partita la tiene.
Future<void> showAssignCardsSheet(BuildContext context, ClubMatch match) =>
    showEditorSheet(context, builder: (_) => _AssignSheet(match: match));

/// Chi può ricevere la nero/oro di [match] (come controlla `assign_special_cards`): i
/// membri attivi della squadra della partita, tranne chi ne ha già la blu elettrico (la
/// blu ha la precedenza).
Set<String> cardCandidates(
  ClubMatch match,
  Iterable<Member> rosa,
  Iterable<SpecialCard> cards,
) {
  final blue = {
    for (final c in cards)
      if (c.matchId == match.id && c.isBlue) c.playerId,
  };
  return {
    for (final m in rosa)
      if (m.active &&
          m.role != ClubRole.pending &&
          m.inTeam(match.team) &&
          !blue.contains(m.id))
        m.id,
  };
}

/// Il reparto in cui [playerId] è già premiato, escluso [reparto] (null = nessuno).
String? repartoTakenBy(
  Map<String, String?> chosen,
  String playerId,
  String reparto,
) {
  for (final r in reparti) {
    if (r != reparto && chosen[r] == playerId) return r;
  }
  return null;
}

/// Aspetta rosa e carte già date, poi mostra le scelte: partire da un elenco vuoto e salvare
/// cancellerebbe le carte assegnate.
class _AssignSheet extends ConsumerWidget {
  const _AssignSheet({required this.match});
  final ClubMatch match;

  static const title = 'Carte speciali della partita';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(specialCardsProvider);
    final rosa = ref.watch(rosaProvider);
    if (cards.hasValue && rosa.hasValue) return _AssignForm(match: match);
    final failed = cards.hasValue ? rosa : cards;
    return EditorSheet(
      title: title,
      changed: () => false,
      fields: [
        SizedBox(
          height: 220,
          child: failed.hasError && (!failed.isLoading || failed.retrying)
              ? ErrorRetry(
                  message: friendlyError(
                    failed.error!,
                    action: 'Caricamento non riuscito',
                  ),
                  onRetry: () => ref
                    ..invalidate(specialCardsProvider)
                    ..invalidate(rosaProvider),
                )
              : const Center(child: GoldLoader()),
        ),
      ],
    );
  }
}

class _AssignForm extends ConsumerStatefulWidget {
  const _AssignForm({required this.match});
  final ClubMatch match;

  @override
  ConsumerState<_AssignForm> createState() => _AssignFormState();
}

class _AssignFormState extends ConsumerState<_AssignForm>
    with EditorSheetState {
  /// Le nero/oro già date per questa partita.
  late final _given = [
    for (final c in ref.read(specialCardsProvider).requireValue)
      if (c.matchId == widget.match.id && c.kind == CardSpecial.neroOro) c,
  ];
  late final _chosen = <String, String?>{
    for (final c in _given) c.reparto: c.playerId,
  };
  late final _bonus = <String, int>{
    for (final r in reparti) r: 5,
    for (final c in _given) c.reparto: c.bonus,
  };

  @override
  Object written() => [
    for (final r in reparti)
      if (_chosen[r] case final id?) '$r $id ${_bonus[r]}',
  ].join(',');

  Future<void> _save() async {
    // Chi non si può più scegliere non si manda (il server lo rifiuterebbe con "non è
    // della squadra"): la sua carta si toglie, come dice l'avviso sotto il reparto.
    final candidates = cardCandidates(
      widget.match,
      ref.read(rosaProvider).value ?? const [],
      ref.read(specialCardsProvider).value ?? const [],
    );
    final awards = [
      for (final r in reparti)
        if (_chosen[r] case final id? when candidates.contains(id))
          CardAward(playerId: id, reparto: r, bonus: _bonus[r] ?? 5),
    ];
    // Un giocatore, una carta (lo rifiuta anche il server).
    if (awards.map((a) => a.playerId).toSet().length != awards.length) {
      return showError(
        'Un giocatore riceve una sola carta nero/oro: scegli giocatori diversi.',
      );
    }
    final messenger = ScaffoldMessenger.of(context);
    var added = 0;
    final done = await saveAndClose(
      () async => added = await ref
          .read(specialCardsRepositoryProvider)
          .assign(widget.match, awards),
      failed: 'Assegnazione non riuscita',
    );
    if (!done) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          awards.isEmpty
              ? 'Nessuna carta nero/oro per questa partita.'
              : added == 0
              ? 'Carte aggiornate: ${awards.length} premiati.'
              : 'Carte assegnate: $added nuove. Annuncio in Comunicazioni.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cards = ref.watch(specialCardsProvider).requireValue;
    final rosa = ref.watch(rosaProvider).requireValue;
    final team = widget.match.team;
    final members =
        rosa
            .where(
              (m) => m.active && m.role != ClubRole.pending && m.inTeam(team),
            )
            .toList()
          ..sort((a, b) => a.displayName.compareTo(b.displayName));
    final blue = cards
        .where((c) => c.matchId == widget.match.id && c.isBlue)
        .toList();
    final blueIds = blue.map((c) => c.playerId).toSet();
    final byId = {for (final m in members) m.id: m};
    final candidates = cardCandidates(widget.match, rosa, cards);
    final everyone = {for (final m in rosa) m.id: m};

    /// Il premiato di prima che non si può più scegliere, con il motivo (null = nessuno).
    String? lost(String reparto) {
      final id = _chosen[reparto];
      if (id == null || candidates.contains(id)) return null;
      final m = everyone[id];
      final why = blueIds.contains(id)
          ? 'ha la blu elettrico di questa partita'
          : m == null || !m.active || m.role == ClubRole.pending
          ? 'non è più nella rosa'
          : 'non gioca più in ${team.label}';
      return '${m?.displayName ?? 'Un ex membro'} $why: salvando, la sua carta '
          'nero/oro si toglie.';
    }

    final p = context.pal;

    return EditorSheet(
      title: _AssignSheet.title,
      changed: changed,
      saving: saving,
      error: error,
      fields: [
        Text(
          matchTitle(widget.match),
          style: TextStyle(fontSize: 15, color: p.textSecondary),
        ),
        const SizedBox(height: 8),
        Text(
          'Un premiato per reparto (una sola carta a testa), con il bonus '
          'sull\'overall. La carta vale 7 giorni.',
          style: TextStyle(fontSize: 14, color: p.textMuted),
        ),
        if (blue.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final c in blue)
            SpecialCardRow(card: c, member: byId[c.playerId]),
          Text(
            'La blu elettrico è automatica e batte la nero/oro.',
            style: TextStyle(fontSize: 13, color: p.textMuted),
          ),
        ],
        for (final r in reparti) ...[
          const SizedBox(height: 12),
          _RepartoPicker(
            reparto: r,
            members: members.where((m) => !blueIds.contains(m.id)).toList(),
            // Chi non si può più scegliere non compare come scelto (e non si
            // manda): lo dice l'avviso sotto.
            value: lost(r) == null ? _chosen[r] : null,
            lost: lost(r),
            takenBy: (id) => repartoTakenBy(_chosen, id, r),
            bonus: _bonus[r] ?? 5,
            onChanged: (id) => setState(() => _chosen[r] = id),
            onBonus: (b) => setState(() => _bonus[r] = b),
          ),
        ],
      ],
      actions: [
        FilledButton.icon(
          onPressed: saving ? null : _save,
          icon: const Icon(Icons.military_tech_rounded),
          label: const Text('Assegna le carte'),
        ),
      ],
    );
  }
}

/// Scelta del premiato di un reparto (prima chi gioca in quel reparto) e del bonus.
/// Chi è già premiato in un altro reparto compare ma non si può scegliere.
class _RepartoPicker extends StatelessWidget {
  const _RepartoPicker({
    required this.reparto,
    required this.members,
    required this.value,
    required this.takenBy,
    required this.bonus,
    required this.onChanged,
    required this.onBonus,
    this.lost,
  });
  final String reparto;
  final List<Member> members;
  final String? value;

  /// Avviso sul premiato di prima che non si può più scegliere (null = nessuno).
  final String? lost;
  final String? Function(String playerId) takenBy;
  final int bonus;
  final ValueChanged<String?> onChanged;
  final ValueChanged<int> onBonus;

  /// [other]: il reparto in cui il giocatore ha già la carta (null = libero).
  static DropdownMenuItem<String?> _item(
    Member m,
    String? other,
    Color disabled,
  ) => DropdownMenuItem(
    value: m.id,
    enabled: other == null,
    child: Text(
      '${m.displayName}${m.fieldPosition == null ? '' : ' (${m.fieldPosition})'}'
      '${other == null ? '' : ' · ha già la carta $other'}',
      overflow: TextOverflow.ellipsis,
      style: other == null ? null : TextStyle(color: disabled),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sorted = List.of(members)
      ..sort((a, b) {
        final ra = repartoOf(a.fieldPosition) == reparto ? 0 : 1;
        final rb = repartoOf(b.fieldPosition) == reparto ? 0 : 1;
        return ra != rb ? ra - rb : a.displayName.compareTo(b.displayName);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String?>(
          initialValue: sorted.any((m) => m.id == value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: '$reparto · ${repartoLabels[reparto]}',
          ),
          items: [
            const DropdownMenuItem(value: null, child: Text('Nessuno')),
            for (final m in sorted)
              _item(m, takenBy(m.id), context.pal.textDisabled),
          ],
          onChanged: onChanged,
        ),
        if (lost case final warning?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: context.pal.warning,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    warning,
                    style: TextStyle(fontSize: 14, color: context.pal.warning),
                  ),
                ),
              ],
            ),
          ),
        if (value != null)
          Row(
            children: [
              Text(
                '+$bonus',
                style: TextStyle(
                  fontFamily: sportFont,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: context.pal.accentText,
                ),
              ),
              Expanded(
                child: Slider(
                  value: bonus.toDouble(),
                  min: 1,
                  max: 5,
                  divisions: 4,
                  label: '+$bonus',
                  onChanged: (v) => onBonus(v.round()),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
