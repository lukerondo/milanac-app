import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/auth/notify_prefs.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/italian_time.dart';
import '../../core/push/alerts.dart';
import '../../core/push/lobby_call.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/big_text.dart';
import '../../shared/faces.dart';
import '../../shared/ui.dart' show HeroText;
import '../calendario/club_event.dart';
import '../calendario/events_repository.dart';
import '../formazione/formation_repository.dart';
import '../formazione/formazione_page.dart' show formationPath;
import '../presenze/evening.dart';
import '../risultati/event_results.dart';
import '../risultati/match_editor.dart';
import '../risultati/opponent_crest.dart';
import '../risultati/result_ui.dart';
import '../risultati/versus.dart';
import '../rosa/member.dart';

/// Nel giorno della partita la card della serata diventa il Match Day: il tabellone con
/// il conto alla rovescia, chi è pronto, la formazione e il codice del party.

/// Quanto dura una partita per il Match Day: dopo, "fischio finale".
const matchLength = Duration(minutes: 150);

/// I convocati si presentano in party trenta minuti prima della partita (regolamento);
/// dieci minuti prima tutti in lobby. A quelle ore partono i due promemoria automatici
/// (match_reminders_tick sul server).
const partyLead = Duration(minutes: 30);
const lobbyLead = Duration(minutes: 10);

/// Lo stemma contro l'avversario e il conto alla rovescia al calcio d'inizio (ore, minuti,
/// secondi); poi "in corso", il pulsante del Direttivo per il risultato e, appena c'è, il
/// punteggio finale.
class MatchDayHeader extends ConsumerStatefulWidget {
  const MatchDayHeader({super.key, required this.event, required this.team});
  final ClubEvent event;
  final Team team;

  @override
  ConsumerState<MatchDayHeader> createState() => _MatchDayHeaderState();
}

class _MatchDayHeaderState extends ConsumerState<MatchDayHeader> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    // Un secondo alla volta, come il tabellone.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Gli orari degli eventi sono in ora italiana.
    final now = italianClock(ref.watch(clockProvider)());
    final kickoff = widget.event.startsAt;
    final left = kickoff.difference(now);
    final headline = matchHeadline(widget.event, widget.team);
    final time = DateFormat('HH:mm').format(kickoff);
    final saved = ref.watch(eventResultsProvider)[widget.event.id];
    final result = hasResult(saved) ? saved : null;
    // Un titolo senza "vs" non dice l'avversario: niente stemma e "VS" inventati.
    final opponent = headline.opponent ?? result?.opponent;
    final canWrite =
        result == null &&
        canHaveResult(widget.event, now) &&
        (ref.watch(profileProvider).value?.isDirettivo ?? false);
    // Una locandina sempre scura, anche nel tema chiaro.
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Stack(
        children: [
          Positioned.fill(child: VersusBackdrop(opponent: opponent)),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 16, 10, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (opponent == null) ...[
                  const ClubCrest(size: 64),
                  const SizedBox(height: 8),
                  Text(
                    widget.event.title.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: posterName,
                  ),
                ] else
                  Fixture(
                    home: FixtureSide(
                      widget.team.label,
                      const ClubCrest(size: 64),
                    ),
                    away: FixtureSide(
                      opponent,
                      OpponentCrest(opponent, size: 64),
                    ),
                    middle: Text(
                      result == null ? 'VS' : scoreText(result),
                      style: const TextStyle(
                        fontFamily: sportFont,
                        fontSize: 30,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        color: HeroText.accent,
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
                if (result != null)
                  Text(
                    'Finale · ${outcomeLabel(result.outcome)}',
                    semanticsLabel:
                        'Finale ${scoreText(result)}, '
                        '${outcomeLabel(result.outcome)}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: HeroText.primary,
                      fontSize: 15,
                    ),
                  )
                else if (left > Duration.zero)
                  _Countdown(left: left, kickoff: time)
                else if (-left < matchLength)
                  _Live(since: time, blink: now.second.isEven)
                else
                  const Text(
                    'Fischio finale: il risultato lo inserisce il Direttivo.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: HeroText.primary, fontSize: 15),
                  ),
                if (headline.detail != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    headline.detail!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: HeroText.secondary,
                      fontSize: 14,
                    ),
                  ),
                ],
                if (canWrite) ...[
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    // Sulla locandina, sempre scura: oro anche nel tema chiaro.
                    style: FilledButton.styleFrom(
                      backgroundColor: MilanacColors.gold,
                      foregroundColor: MilanacColors.ink,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    onPressed: () =>
                        showEventResultEditor(context, ref, widget.event),
                    icon: const Icon(Icons.scoreboard_rounded),
                    label: const Text(
                      'Inserisci il risultato',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ] else if (result != null) ...[
                  const SizedBox(height: 6),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: HeroText.accent,
                    ),
                    onPressed: () => context.push('/partita/${result.id}'),
                    child: const Text('Vedi la partita'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ore, minuti e secondi nelle caselle del tabellone (sempre scure, come in TV).
class _Countdown extends StatelessWidget {
  const _Countdown({required this.left, required this.kickoff});
  final Duration left;
  final String kickoff;

  @override
  Widget build(BuildContext context) {
    String two(int n) => n.toString().padLeft(2, '0');
    final parts = [
      two(left.inHours),
      two(left.inMinutes % 60),
      two(left.inSeconds % 60),
    ];
    Widget box(String text) => Container(
      width: 52,
      padding: const EdgeInsets.symmetric(vertical: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [MilanacColors.surfaceHigh, MilanacColors.black],
        ),
        border: Border.all(color: MilanacColors.gold.withValues(alpha: .6)),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: sportFont,
          fontSize: 28,
          fontWeight: FontWeight.w700,
          height: 1.1,
          color: MilanacColors.ivory,
        ),
      ),
    );
    final colon = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        ':',
        style: TextStyle(
          fontFamily: sportFont,
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: HeroText.accent,
        ),
      ),
    );
    return Semantics(
      label:
          'Calcio d\'inizio alle $kickoff, tra ${left.inHours} ore e '
          '${left.inMinutes % 60} minuti',
      excludeSemantics: true,
      child: Column(
        children: [
          // Le caselle hanno una misura fissa: al doppio le cifre andrebbero a capo.
          LimitedText(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                box(parts[0]),
                colon,
                box(parts[1]),
                colon,
                box(parts[2]),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'al calcio d\'inizio · $kickoff',
            style: const TextStyle(color: HeroText.primary, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

/// La partita in corso: il pallino rosso che lampeggia, come la scritta LIVE in TV.
class _Live extends StatelessWidget {
  const _Live({required this.since, required this.blink});
  final String since;
  final bool blink;

  @override
  Widget build(BuildContext context) {
    const p = AppPalette.dark;
    // Su uno schermo stretto "dalle 21:30" va a capo invece di sbordare.
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        AnimatedOpacity(
          opacity: blink ? 1 : .25,
          duration: const Duration(milliseconds: 300),
          child: Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(shape: BoxShape.circle, color: p.danger),
          ),
        ),
        Text(
          'IN CORSO',
          style: TextStyle(
            fontFamily: sportFont,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
            color: p.text,
          ),
        ),
        Text(
          ' · dalle $since',
          style: TextStyle(color: p.textSecondary, fontSize: 15),
        ),
      ],
    );
  }
}

/// Sotto le risposte: chi è pronto (presenti e in ritardo), la formazione e il codice del
/// party, da copiare (il Direttivo lo scrive e lo cambia).
class MatchDayExtras extends ConsumerWidget {
  const MatchDayExtras({
    super.key,
    required this.event,
    required this.team,
    required this.ready,
    this.absent = false,
  });
  final ClubEvent event;
  final Team team;
  final List<Member> ready;

  /// Chi guarda stasera è assente: i promemoria non gli arrivano.
  final bool absent;

  Future<void> _copy(BuildContext context, String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    Haptics.tap();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Codice del party copiato.')),
      );
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _PartyCodeDialog(initial: event.partyCode),
    );
    if (code == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(eventsRepositoryProvider).setPartyCode(event.id, code);
      Haptics.confirm();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(friendlyError(e, action: 'Salvataggio non riuscito')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final me = ref.watch(profileProvider).value;
    final isDirettivo = me?.isDirettivo ?? false;
    final today = italianDay(ref.watch(clockProvider)());
    final formation = ref.watch(formationProvider(team)).value;
    final published = formation != null && formation.isPublishedOn(today);
    // Chi c'è la trova già in cima alla Home (HomeLineup).
    final alreadyTold =
        published && !absent && (me?.teams.contains(team) ?? false);
    final code = event.partyCode;
    Widget row({
      required IconData icon,
      required String text,
      String? semantics,
      VoidCallback? onTap,
      List<Widget> actions = const [],
    }) => InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Icon(icon, size: 22, color: p.accentText),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                semanticsLabel: semantics,
                style: TextStyle(fontSize: 15, color: p.text),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(color: p.border, height: 1),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              'PRONTI',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.3,
                color: p.textMuted,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ready.isEmpty
                  ? Text(
                      'Ancora nessuno.',
                      style: TextStyle(color: p.textSecondary, fontSize: 14),
                    )
                  : Faces(ready, what: 'pronti'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (!alreadyTold)
          row(
            icon: Icons.groups_rounded,
            text: published
                ? 'Formazione ${formation.publishedModule ?? formation.module} '
                      'pubblicata'
                : 'La formazione non è ancora pubblicata',
            onTap: () => context.go(formationPath(team)),
            actions: [
              Icon(Icons.chevron_right_rounded, color: p.textSecondary),
            ],
          ),
        row(
          icon: Icons.sports_esports_rounded,
          text: code != null
              ? 'Party: $code'
              : isDirettivo
              ? 'Scrivi il codice del party'
              : 'Il codice del party arriva dal Direttivo',
          onTap: code != null
              ? () => _copy(context, code)
              : isDirettivo
              ? () => _edit(context, ref)
              : null,
          actions: [
            if (code != null)
              IconButton(
                tooltip: 'Copia il codice',
                onPressed: () => _copy(context, code),
                icon: Icon(Icons.copy_rounded, color: p.accentText),
              ),
            if (isDirettivo)
              IconButton(
                tooltip: code == null ? 'Scrivi il codice' : 'Cambia il codice',
                onPressed: () => _edit(context, ref),
                icon: Icon(Icons.edit_rounded, color: p.textSecondary),
              ),
          ],
        ),
        _Reminders(event: event, absent: absent),
      ],
    );
  }
}

/// I promemoria della partita: gli orari (trenta minuti prima, tutti in party come da
/// regolamento, e dieci minuti prima, tutti in lobby), che sono spenti (porta alle
/// impostazioni) o che non arrivano a chi è assente (come sul server); per il Direttivo,
/// nelle ore della partita, "Chiama" la squadra in lobby.
class _Reminders extends ConsumerStatefulWidget {
  const _Reminders({required this.event, required this.absent});
  final ClubEvent event;
  final bool absent;

  @override
  ConsumerState<_Reminders> createState() => _RemindersState();
}

class _RemindersState extends ConsumerState<_Reminders> {
  late final Timer _tick;
  bool _calling = false;

  @override
  void initState() {
    super.initState();
    // Il testo cambia con l'ora (prima i due promemoria, poi il party e la lobby).
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _call() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Chiamare la squadra in lobby?'),
        content: const Text(
          'Compare in chat, con una notifica per chi le riceve. Dopo puoi '
          'mandarla anche nel gruppo, per chi ha l\'app chiusa.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Chiama'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(eventsRepositoryProvider);
    setState(() => _calling = true);
    try {
      await repo.callToLobby(widget.event.id);
      Haptics.confirm();
      messenger.showSnackBar(lobbyCalledBar(widget.event));
    } catch (e) {
      // Al posto della conferma di prima, se è ancora lì.
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(friendlyError(e, action: 'Chiamata non partita')),
        ),
      );
    } finally {
      if (mounted) setState(() => _calling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final profile = ref.watch(profileProvider).value;
    final on = profile?.notifyPrefs.isOn(NotifyCategory.partite) ?? true;
    // Dove non suona niente gli orari si leggono, senza promettere promemoria.
    final rings = ref.watch(alertsProvider) != Alerts.none;
    final now = italianClock(ref.watch(clockProvider)());
    final start = widget.event.startsAt;
    final party = start.subtract(partyLead);
    final lobby = start.subtract(lobbyLead);
    final canCall =
        (profile?.isDirettivo ?? false) &&
        !now.isBefore(start.subtract(lobbyCallWindow)) &&
        !now.isAfter(start.add(lobbyCallWindow));
    final hm = DateFormat('HH:mm');
    final started = !now.isBefore(start);
    final absent = widget.absent;
    final String? text = started
        ? (canCall ? 'Manca qualcuno? Chiamalo in lobby' : null)
        : absent
        ? (canCall
              ? 'Chiama la squadra in lobby'
              : 'Sei assente: niente promemoria')
        : !on
        ? 'Promemoria partita spenti'
        : now.isBefore(party)
        ? '${rings ? 'Promemoria: in' : 'In'} party alle ${hm.format(party)}, in '
              'lobby alle ${hm.format(lobby)}'
        : now.isBefore(lobby)
        ? 'Tutti in party! In lobby alle ${hm.format(lobby)}'
        : 'Lobby aperta: si entra!';
    if (text == null) return const SizedBox.shrink();
    // Spenti dalle impostazioni: il tocco porta lì. Assente: non arrivano e basta.
    final off = !on && !started && !absent;
    final muted = off || (absent && !started && !canCall);
    return InkWell(
      onTap: off ? () => context.push('/impostazioni?sezione=notifiche') : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Icon(
              muted
                  ? Icons.notifications_off_rounded
                  : rings
                  ? Icons.notifications_active_rounded
                  : Icons.schedule_rounded,
              size: 22,
              color: muted ? p.textMuted : p.accentText,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text, style: TextStyle(fontSize: 15, color: p.text)),
            ),
            if (off) Icon(Icons.chevron_right_rounded, color: p.textSecondary),
            if (canCall)
              TextButton.icon(
                onPressed: _calling ? null : _call,
                icon: const Icon(Icons.campaign_rounded),
                label: const Text('Chiama'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Il Direttivo scrive (o toglie) il codice del party.
class _PartyCodeDialog extends StatefulWidget {
  const _PartyCodeDialog({this.initial});
  final String? initial;

  @override
  State<_PartyCodeDialog> createState() => _PartyCodeDialogState();
}

class _PartyCodeDialogState extends State<_PartyCodeDialog> {
  late final _code = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Codice del party'),
    content: TextField(
      controller: _code,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(
        labelText: 'Codice',
        hintText: 'es. MILANAC21',
        helperText: 'Lo vedono tutti nella Home, da copiare.',
      ),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      if (widget.initial != null)
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Togli'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _code.text),
        child: const Text('Salva'),
      ),
    ],
  );
}
