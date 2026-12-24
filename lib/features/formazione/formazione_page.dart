import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/clock.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/italian_time.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart';
import '../../shared/async_view.dart';
import '../../shared/column_sides.dart';
import '../../shared/gold_loader.dart';
import '../../shared/member_photo.dart';
import '../../shared/ui.dart';
import '../calendario/club_event.dart';
import '../calendario/events_repository.dart';
import '../carta/card_colors.dart';
import '../carta/card_stats.dart';
import '../carta/carta_page.dart' show openPlayerCard;
import '../carta/mini_card.dart' show CardPortrait;
import '../carte/special_cards_repository.dart';
import '../direttivo/direttivo_page.dart' show TonightAttendancePage;
import '../presenze/attendance.dart';
import '../presenze/attendance_ui.dart';
import '../presenze/evening.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'empty_pitch.dart';
import 'formation_pdf.dart';
import 'formation_repository.dart';
import 'lineup_news.dart';
import 'modules.dart';
import 'perspective_pitch.dart';
import 'team_tonight.dart';

/// La squadra chiesta dalla rotta della formazione (`/formazione?squadra=futuro`, i valori
/// sono i nomi di [Team]); null = nessuna, si mostra quella del giocatore.
Team? formationTeamOf(Uri uri) => Team.parse(uri.queryParameters['squadra']);

/// La rotta della formazione di [team] (senza squadra: quella del giocatore), per
/// "Vedi formazione", la Home e le notifiche.
String formationPath([Team? team]) =>
    team == null ? '/formazione' : '/formazione?squadra=${team.name}';

/// Sezione Formazione: la formazione pubblicata, in sola lettura (anche per il Direttivo,
/// che la prepara e la pubblica con "Modifica").
class FormazionePage extends StatelessWidget {
  const FormazionePage({super.key, this.team});

  /// La squadra chiesta dalla rotta (`?squadra=`), mostrata all'apertura.
  final Team? team;

  @override
  Widget build(BuildContext context) =>
      FormationBoard(editable: false, team: team);
}

/// Editor delle formazioni (Sala Direttivo e "Modifica").
class FormationEditorPage extends StatelessWidget {
  const FormationEditorPage({super.key, this.team});

  /// La squadra chiesta dalla sezione che lo apre: con la stessa, sezione ed editor
  /// mostrano e cambiano la stessa squadra (vedi [formationTeamProvider]).
  final Team? team;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Indietro',
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      title: const Text('FORMAZIONI'),
      flexibleSpace: const Align(
        alignment: Alignment.topCenter,
        child: GoldRule(),
      ),
    ),
    body: ContentWidth(child: FormationBoard(editable: true, team: team)),
  );
}

/// Apre l'editor delle formazioni a schermo intero.
void openFormationEditor(BuildContext context, {Team? team}) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => FormationEditorPage(team: team)),
    );

/// La prossima partita della squadra (per "vs Atletico Virtuale · gio 21:30").
String? _nextMatchLabel(List<ClubEvent> events, Team team, DateTime now) {
  final from = italianClock(now).subtract(const Duration(hours: 3));
  final next =
      events
          .where(
            (e) =>
                e.type.isMatch &&
                e.concerns({team}) &&
                e.startsAt.isAfter(from),
          )
          .toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  final e = next.firstOrNull;
  if (e == null) return null;
  final headline = matchHeadline(e, team);
  final who = headline.opponent == null
      ? headline.title
      : 'vs ${headline.opponent}';
  return '$who · ${DateFormat('EEE HH:mm', 'it').format(e.startsAt)}';
}

/// "4 giocatori in campo, 7 ruoli all'IA. …"
String formationSummary(int onField, int ai) {
  final players = onField == 1
      ? '1 giocatore in campo'
      : '$onField giocatori in campo';
  final roles = ai == 0
      ? ''
      : ai == 1
      ? ", 1 ruolo all'IA"
      : ", $ai ruoli all'IA";
  return '$players$roles. Chi è in panchina resta a disposizione '
      'per tutta la serata.';
}

/// La squadra mostrata in Formazione, nella sezione e nell'editor. All'apertura è
/// quella chiesta dalla rotta (`?squadra=`, la chiave di questa famiglia) o, senza,
/// quella del giocatore (MILANAC se è in entrambe). "Modifica" apre l'editor con la
/// stessa chiave, quindi sulla stessa squadra, e il pulsante del PDF nella barra in alto
/// (che legge la stessa rotta) scarica quella.
final formationTeamProvider = NotifierProvider.autoDispose
    .family<FormationTeam, Team, Team?>(FormationTeam.new);

class FormationTeam extends Notifier<Team> {
  FormationTeam(this.requested);

  /// La squadra chiesta dalla rotta (null = nessuna).
  final Team? requested;

  @override
  Team build() {
    if (requested case final team?) return team;
    final mine = ref.read(profileProvider).value?.teams ?? const {Team.milanac};
    return mine.contains(Team.milanac) ? Team.milanac : Team.futuro;
  }

  void select(Team team) => state = team;
}

/// I membri attivi, per id (anche chi è schierato in una squadra che non è la sua).
Map<String, Member> _activeMembers(List<Member> all) => {
  for (final m in all)
    if (m.active && m.role != ClubRole.pending) m.id: m,
};

/// La panchina: i giocatori della squadra non schierati, in ordine di nome.
List<Member> _benchOf(Formation f, Iterable<Member> active) =>
    active
        .where(
          (m) => m.teams.contains(f.team) && !f.players.containsValue(m.id),
        )
        .toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));

/// Condivide il PDF di [formation] (campo, titolari e panchina), con le foto dei
/// titolari che si riescono a prendere in pochi secondi (le altre: la sagoma).
Future<void> _sharePdf(
  BuildContext context,
  WidgetRef ref,
  Formation formation,
  List<Member> all,
) async {
  final members = _activeMembers(all);
  final tonight = ref.read(teamTonightProvider(formation.team));
  final photos = <String, Uint8List>{};
  await Future.wait([
    for (final id in formation.players.values)
      if (members[id]?.avatarPath case final path?)
        ref
            .read(photoBytesProvider(path).future)
            .timeout(const Duration(seconds: 6))
            .then((bytes) {
              if (bytes != null) photos[id] = bytes;
            })
            .catchError((_) {}),
  ]);
  if (!context.mounted) return;
  await shareFormationPdf(
    context,
    formation: formation,
    members: members,
    bench: [
      for (final m in _benchOf(formation, members.values))
        // Come nella pagina e nell'annuncio: chi stasera è assente non è in panchina.
        if (!formation.isPublishedOn(tonight.today) || !tonight.isOut(m.id)) m,
    ],
    specials: ref.read(activeSpecialCardsProvider),
    photos: photos,
  );
}

/// Pulsante per la barra in alto della sezione Formazione: scarica il PDF della
/// formazione pubblicata della squadra mostrata (spento finché non è pubblicata).
class FormationPdfAction extends ConsumerWidget {
  const FormationPdfAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // La barra è della sezione: la squadra chiesta sta nella sua rotta (fuori dal
    // router, come nei test della barra, nessuna).
    final requested = GoRouter.maybeOf(context) == null
        ? null
        : formationTeamOf(GoRouterState.of(context).uri);
    final team = ref.watch(formationTeamProvider(requested));
    final formation = ref.watch(formationProvider(team)).value;
    final all = ref.watch(rosaProvider).value;
    final ready = formation != null && formation.isPublished && all != null;
    return IconButton(
      tooltip: 'Scarica il PDF della formazione',
      icon: const Icon(Icons.download_rounded),
      // La barra in alto è scura in tutti e due i temi.
      disabledColor: MilanacColors.ivory.withValues(alpha: .38),
      onPressed: ready
          ? () => _sharePdf(context, ref, formation.publishedView, all)
          : null,
    );
  }
}

class FormationBoard extends ConsumerStatefulWidget {
  const FormationBoard({super.key, required this.editable, this.team});

  /// true nell'editor: si modifica la bozza e si pubblica.
  final bool editable;

  /// La squadra chiesta dalla rotta (vedi [formationTeamProvider]).
  final Team? team;

  @override
  ConsumerState<FormationBoard> createState() => _FormationBoardState();
}

class _FormationBoardState extends ConsumerState<FormationBoard> {
  /// Le modifiche del Direttivo, per squadra. Lasciano il posto solo a una lettura nuova
  /// arrivata dal server (vedi [_received]): prima bastava tornare sull'app senza rete e si
  /// ripartiva da una formazione vecchia, cancellando quella appena salvata.
  final _drafts = <Team, Formation>{};

  /// La squadra mostrata: la stessa nella sezione e nell'editor aperto da lì.
  NotifierProvider<FormationTeam, Team> get _teamProvider =>
      formationTeamProvider(widget.team);

  /// Squadra mostrata.
  Team get _team => ref.read(_teamProvider);

  /// Salvataggi in coda: uno alla volta, nell'ordine delle modifiche.
  Future<void> _saves = Future.value();

  /// Salvataggi non ancora finiti: intanto "Pubblica" aspetta.
  var _pendingSaves = 0;
  var _publishing = false;

  /// Ultima formazione salvata davvero, per squadra: ci si torna se un salvataggio non
  /// riesce, e il suo id serve alle modifiche fatte mentre la formazione nasceva.
  final _lastSaved = <Team, Formation>{};

  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    // La formazione la pubblica il Direttivo da un altro telefono: si rilegge da sola quando
    // l'app torna in primo piano (vedi formationProvider) e, per chi la guarda, ogni minuto.
    if (!widget.editable) {
      _refresh = Timer.periodic(const Duration(minutes: 1), (_) => _reload());
    }
    // E a ogni apertura: la Home la tiene già in memoria, magari quella di prima.
    if (ref.exists(formationProvider(_team))) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
    }
  }

  /// La scheda Partite resta viva quando si passa a un'altra scheda: tornando a vederla
  /// (anche aprendo la notifica della formazione) si rilegge.
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
    }
    _visible = visible;
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  void _reload() {
    if (mounted) ref.invalidate(formationProvider);
  }

  /// Una lettura nuova dal server: senza salvataggi in corso la versione buona è la sua.
  void _received(Team team, AsyncValue<Formation> read) {
    final f = read.value;
    if (f == null || read.isLoading || read.hasError) return;
    if (_pendingSaves > 0 || _publishing) return;
    _lastSaved[team] = f;
    _drafts.remove(team);
  }

  /// Mostra subito la modifica e la salva. [change] parte dall'ultima versione, anche se è
  /// arrivata mentre era aperto un foglio di scelta. I salvataggi vanno uno alla volta,
  /// nell'ordine delle modifiche: ognuno salva la formazione intera, quindi vince l'ultima.
  Future<void> _update(Team team, Formation Function(Formation f) change) {
    final from = _drafts[team] ?? ref.read(formationProvider(team)).value;
    if (from == null) return Future.value();
    final f = change(from);
    final repository = ref.read(formationRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _drafts[team] = f;
      _pendingSaves++;
    });
    return _saves = _saves.then((_) async {
      try {
        final id = f.id.isNotEmpty ? f.id : _lastSaved[team]?.id ?? '';
        final saved = await repository.save(f.copyWith(id: id));
        _lastSaved[team] = saved;
        if (mounted && identical(_drafts[team], f)) {
          setState(() => _drafts[team] = saved);
        }
      } catch (e) {
        // Si torna all'ultima salvata (se non c'è, a quella letta dal server).
        if (mounted && identical(_drafts[team], f)) {
          setState(() {
            _drafts.remove(team);
            if (_lastSaved[team] case final last?) _drafts[team] = last;
          });
        }
        messenger.showSnackBar(
          SnackBar(
            content: Text(friendlyError(e, action: 'Salvataggio non riuscito')),
          ),
        );
      } finally {
        _pendingSaves--;
        if (mounted) setState(() {});
        if (_pendingSaves == 0) container.invalidate(formationProvider);
      }
    });
  }

  /// Pubblica [f], quella che il Direttivo ha davanti (già salvata: con un salvataggio in
  /// corso il pulsante è spento), anche se intanto ne arriva un'altra. Prima dice quali
  /// titolari stasera non ci sono.
  Future<void> _publish(Formation f, Map<String, Member> members) async {
    final tonight = ref.read(teamTonightProvider(f.team));
    final starters = tonight.split([
      for (final id in f.players.values) ?members[id],
    ]);
    final absent = starters?.absent ?? const <Member>[];
    final silent = starters?.silent ?? const <Member>[];
    final repository = ref.read(formationRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Pubblicare la formazione?'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (absent.isNotEmpty)
              _StartersWarning(absent, AttendanceStatus.assente),
            if (silent.isNotEmpty) _StartersWarning(silent, null),
            Text(
              tonight.plays == false
                  ? 'Stasera ${f.team.label} non gioca. La formazione vale solo '
                        "per oggi: per un'altra serata pubblicala quel giorno."
                  : '${f.team.label} la trova subito nella Home, in Formazione '
                        'e in Comunicazioni.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            // Su una riga sola anche con lo schermo piccolo e le scritte grandi.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(absent.isEmpty ? 'Pubblica' : 'Pubblica lo stesso'),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _publishing = true);
    try {
      final published = await repository.publish(f);
      Haptics.heavy();
      _lastSaved[f.team] = published;
      _drafts[f.team] = published;
      container.invalidate(formationProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Formazione pubblicata: ${f.team.label} la legge in Comunicazioni.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(friendlyError(e, action: 'Pubblicazione non riuscita')),
        ),
      );
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  /// Trascinando in giù si rilegge la formazione (senza rete la pagina lo segnala
  /// e continua a riprovare da sola).
  Future<void> _pullToRefresh() async {
    try {
      await ref
          .refresh(formationProvider(_team).future)
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDirettivo = ref.watch(profileProvider).value?.isDirettivo ?? false;
    final canEdit = widget.editable && isDirettivo;
    final team = ref.watch(_teamProvider);
    final saved = ref.watch(formationProvider(team));
    final rosa = ref.watch(rosaProvider);
    final now = ref.watch(clockProvider)();
    final tonight = ref.watch(teamTonightProvider(team));
    final me = ref.watch(currentUserIdProvider);
    final events = ref.watch(eventsProvider).value ?? const <ClubEvent>[];
    if (canEdit) {
      // Tutte e due: tornando su una squadra modificata prima si riparte da quella giusta.
      for (final t in Team.values) {
        ref.listen(formationProvider(t), (_, read) => _received(t, read));
      }
    }

    void retry() {
      ref.invalidate(formationProvider(team));
      ref.invalidate(rosaProvider);
    }

    return Column(
      children: [
        _Band(
          team: team,
          onTeam: (t) => ref.read(_teamProvider.notifier).select(t),
          status: _StatusRow(
            formation: _drafts[team] ?? saved.value,
            today: tonight.today,
            forPlayers: !canEdit,
            nextMatch: _nextMatchLabel(events, team, now),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _pullToRefresh,
            child: AsyncView(
              value: saved,
              onRetry: retry,
              data: (savedFormation) => AsyncView(
                value: rosa,
                onRetry: retry,
                data: (all) => _board(
                  canEdit: canEdit,
                  isDirettivo: isDirettivo,
                  current: _drafts[team] ?? savedFormation,
                  tonight: tonight,
                  me: me,
                  all: all,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _board({
    required bool canEdit,
    required bool isDirettivo,
    required Formation current,
    required TeamTonight tonight,
    required String? me,
    required List<Member> all,
  }) {
    final p = context.pal;
    final team = current.team;
    // I giocatori vedono la versione pubblicata, il Direttivo (nell'editor) la bozza.
    final formation = canEdit ? current : current.publishedView;
    // Quella di un'altra sera non deve sembrare quella di stasera: in grigio, senza
    // panchina né battitori.
    final old = !canEdit && !current.isPublishedOn(tonight.today);
    // Tutti i membri (per mostrare chi è già schierato) e quelli della squadra (per le scelte).
    final allMembers = _activeMembers(all);
    final members = {
      for (final m in allMembers.values)
        if (m.teams.contains(team)) m.id: m,
    };
    final bench = _benchOf(formation, allMembers.values);
    final onField = [
      for (final (i, _) in formation.slots.indexed)
        if (allMembers.containsKey(formation.players[i])) i,
    ].length;

    void sharePdf() => _sharePdf(context, ref, formation, all);
    void edit() => openFormationEditor(context, team: widget.team);

    Future<void> pick(int i, SlotPosition slot, Member? current) async {
      final choice = await _pickPlayer(
        context,
        slot: slot,
        current: current,
        members: members.values.toList(),
        formation: formation,
        tonight: tonight,
      );
      if (choice == null || !mounted) return;
      await _update(team, (f) => f.assign(i, choice.isEmpty ? null : choice));
    }

    final buttonText = const TextStyle(
      fontFamily: bodyFont,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    );

    return ListView(
      // Si trascina in giù per rileggere anche quando la pagina è quasi vuota.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        if (!canEdit && !current.isPublished)
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
            child: Column(
              children: [
                const EmptyPitch(),
                const SizedBox(height: 10),
                Text(
                  'La formazione di ${team.label} non è ancora stata pubblicata.\n'
                  'Appena esce la trovi qui, nella Home e in Comunicazioni.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textSecondary, fontSize: 15),
                ),
                if (isDirettivo) ...[
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: edit,
                    child: const Text('Prepara la formazione'),
                  ),
                ],
              ],
            ),
          )
        else ...[
          if (canEdit) ...[
            const SectionLabel('Modulo'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final module in formationModules.keys)
                  FilterPill(
                    label: module,
                    selected: formation.module == module,
                    onTap: () {
                      if (formation.module != module) {
                        _update(team, (f) => f.copyWith(module: module));
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ] else ...[
            FormationHeadline(
              formation: formation,
              onPrepare: isDirettivo ? edit : null,
            ),
            if (old) ...[
              SectionLabel(
                'Ultima: ${_publishedDay(formation)} · ${formation.module}',
              ),
              const SizedBox(height: 8),
            ],
          ],
          _faded(
            old,
            Semantics(
              label: old
                  ? 'Formazione del ${_publishedDay(formation)}, '
                        '${formation.module}'
                  : 'Campo con la formazione ${formation.module}: '
                        '${formationSummary(onField, formation.slots.length - onField)}',
              child: AspectRatio(
                aspectRatio: .8,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final pitch = PitchPerspective(box.biggest);
                    // Dalle carte lontane alle vicine: quelle davanti coprono le altre.
                    final order = [
                      for (final (i, slot) in formation.slots.indexed)
                        (i, slot, allMembers[formation.players[i]]),
                    ]..sort((a, b) => a.$2.y.compareTo(b.$2.y));
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Positioned.fill(
                          child: CustomPaint(
                            painter: PerspectivePitchPainter(),
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: CardShadowsPainter([
                              for (final s in formation.slots) (s.x, s.y),
                            ]),
                          ),
                        ),
                        // Ogni carta sta in piedi sul suo posto, più piccola in fondo.
                        for (final (i, slot, member) in order)
                          _standing(
                            pitch,
                            slot,
                            _PitchCard(
                              slot: slot,
                              member: member,
                              mine:
                                  !canEdit &&
                                  !old &&
                                  member != null &&
                                  member.id == me,
                              presence: canEdit && member != null
                                  ? _presenceOnPitch(tonight, member.id)
                                  : null,
                              onTap: canEdit
                                  ? () => pick(i, slot, member)
                                  : member == null
                                  ? null
                                  : () => openPlayerCard(context, member.id),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (canEdit) _TonightRow(members: members.values, tonight: tonight),
          if (!old) ...[
            Text(
              formationSummary(onField, formation.slots.length - onField),
              style: TextStyle(color: p.textSecondary, fontSize: 15),
            ),
            const SizedBox(height: 12),
          ],
          if (canEdit) ...[
            Text(
              'Tocca un posto per scegliere il giocatore. Le modifiche restano '
              'in bozza finché non pubblichi.',
              style: TextStyle(color: p.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 22),
            // Chi batte si sceglie tra i titolari: chi esce dal campo perde i suoi
            // ruoli (Formation.assign), quindi non si pubblica mai un battitore in
            // panchina.
            _SetPiecesSection(
              formation: formation,
              members: allMembers,
              onPick: (role) async {
                final choice = await _pickTaker(
                  context,
                  role: role,
                  formation: formation,
                  members: allMembers,
                );
                if (choice == null || !mounted) return;
                await _update(
                  team,
                  (f) => f.withSetPiece(role, choice.isEmpty ? null : choice),
                );
              },
            ),
            const SizedBox(height: 16),
            // Si pubblica solo a salvataggio finito.
            FilledButton.icon(
              onPressed: _pendingSaves > 0 || _publishing
                  ? null
                  : () => _publish(formation, allMembers),
              icon: _pendingSaves > 0 || _publishing
                  ? const SizedBox.square(
                      dimension: 18,
                      child: GoldLoader(size: 18),
                    )
                  : const Icon(Icons.campaign_rounded),
              label: Text(
                _pendingSaves > 0
                    ? 'Salvataggio in corso…'
                    : _publishing
                    ? 'Pubblicazione in corso…'
                    : formation.isPublishedOn(tonight.today) &&
                          !formation.hasUnpublishedChanges
                    ? 'Ripubblica e avvisa i giocatori'
                    : 'Pubblica la formazione di stasera',
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(textStyle: buttonText),
              onPressed: sharePdf,
              child: const Text('Condividi PDF'),
            ),
          ] else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(textStyle: buttonText),
                    onPressed: sharePdf,
                    child: const Text('Condividi PDF'),
                  ),
                ),
                // Se manca quella di stasera, "Prepara la formazione" è già in cima.
                if (isDirettivo && !(old && tonight.plays == true)) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(textStyle: buttonText),
                      onPressed: edit,
                      child: const Text('Modifica'),
                    ),
                  ),
                ],
              ],
            ),
          // Ai giocatori solo i ruoli assegnati (nessuna sezione se non ce ne sono).
          if (!canEdit &&
              !old &&
              SetPiece.values.any(
                (r) => allMembers.containsKey(formation.setPieces[r]),
              )) ...[
            const SizedBox(height: 22),
            _SetPiecesSection(formation: formation, members: allMembers),
          ],
          if (!old) _Bench(members: bench, tonight: tonight, editable: canEdit),
        ],
      ],
    );
  }
}

/// La fascia in alto: MILANAC | FUTURO e lo stato della formazione.
class _Band extends StatelessWidget {
  const _Band({required this.team, required this.onTeam, required this.status});
  final Team team;
  final ValueChanged<Team> onTeam;
  final Widget status;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return WideBand(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedTabs(
              labels: [for (final t in Team.values) teamTabLabel(t)],
              selected: Team.values.indexOf(team),
              onSelected: (i) => onTeam(Team.values[i]),
            ),
            status,
          ],
        ),
      ),
    );
  }
}

/// "24 dicembre": il giorno italiano in cui [f] è stata pubblicata.
String _publishedDay(Formation f) =>
    DateFormat('d MMMM', 'it').format(italianClock(f.publishedAt!));

/// Una formazione vecchia in campo: in bianco e nero e più spenta.
Widget _faded(bool old, Widget child) => old
    ? Opacity(
        opacity: .6,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            .2126, .7152, .0722, 0, 0, //
            .2126, .7152, .0722, 0, 0, //
            .2126, .7152, .0722, 0, 0, //
            0, 0, 0, 1, 0, //
          ]),
          child: child,
        ),
      )
    : child;

/// Stato della formazione (bozza, pubblicata, modificata), modulo e prossima partita.
class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.formation,
    required this.today,
    required this.forPlayers,
    required this.nextMatch,
  });

  /// null = non ancora caricata.
  final Formation? formation;

  /// Oggi in Italia.
  final DateTime today;

  /// Vista dei giocatori: solo quella uscita oggi (di una vecchia dice la pagina).
  final bool forPlayers;
  final String? nextMatch;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final f = formation;
    final out = f != null && f.isPublishedOn(today);
    final (String, Color, Color)? state = f == null || forPlayers && !out
        ? null
        : out
        ? f.hasUnpublishedChanges && !forPlayers
              ? ('Modificata dopo la pubblicazione', p.warning, p.warningBg)
              : ('Pubblicata oggi', p.success, p.successBg)
        : f.isPublished && !f.hasUnpublishedChanges
        ? ('Ultima: ${_publishedDay(f)}', p.textSecondary, p.surfaceHigh)
        : ('Bozza, non pubblicata', p.textSecondary, p.surfaceHigh);
    final module = f == null
        ? null
        : forPlayers
        ? (out ? f.publishedView.module : null)
        : f.module;
    final children = [
      if (state != null)
        _StatusPill(label: state.$1, color: state.$2, background: state.$3),
      if (module != null)
        _StatusPill(
          label: module,
          color: p.text,
          background: p.surfaceHigh,
          border: p.borderStrong,
        ),
      if (nextMatch != null)
        Text(
          nextMatch!,
          style: TextStyle(color: p.textSecondary, fontSize: 14),
        ),
    ];
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.color,
    required this.background,
    this.border,
  });
  final String label;
  final Color color;
  final Color background;
  final Color? border;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
      border: border == null ? null : Border.all(color: border!),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w700),
    ),
  );
}

/// Nell'editor, sotto il campo: quanti ci sono stasera. Toccandola si aprono le presenze.
class _TonightRow extends StatelessWidget {
  const _TonightRow({required this.members, required this.tonight});

  /// I giocatori della squadra.
  final Iterable<Member> members;
  final TeamTonight tonight;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final split = tonight.split(members);
    if (split == null || members.isEmpty) return const SizedBox.shrink();
    final late = split.here
        .where(
          (m) => tonight.answerOf(m.id)?.status == AttendanceStatus.ritardo,
        )
        .length;
    final here = split.here.length - late;
    final absent = split.absent.length, silent = split.silent.length;
    final counts = [
      if (here > 0) '$here ${here == 1 ? 'presente' : 'presenti'}',
      if (late > 0) '$late in ritardo',
      if (absent > 0) '$absent ${absent == 1 ? 'assente' : 'assenti'}',
      if (silent > 0) '$silent senza risposta',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            radius: 14,
            onTap: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(
                builder: (_) => const TonightAttendancePage(),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Stasera: ${counts.join(' · ')}',
                    style: TextStyle(
                      color: p.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: p.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La panchina e, a parte, chi stasera non c'è; nell'editor ([editable]) anche chi non ha
/// risposto, che ai giocatori risulta in panchina fino alle 18:30 e poi assente, come
/// nell'annuncio in Comunicazioni.
class _Bench extends StatelessWidget {
  const _Bench({
    required this.members,
    required this.tonight,
    required this.editable,
  });

  /// I giocatori della squadra non schierati.
  final List<Member> members;
  final TeamTonight tonight;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final split = editable ? tonight.split(members) : null;
    List<Member> out(bool value) => [
      for (final m in members)
        if (tonight.isOut(m.id) == value) m,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (title, group)) in [
          ('Panchina', split?.here ?? out(false)),
          ('Non hanno risposto', split?.silent ?? const <Member>[]),
          ('Assenti stasera', split?.absent ?? out(true)),
        ].indexed)
          if (i == 0 || group.isNotEmpty) ...[
            const SizedBox(height: 22),
            SectionLabel(title),
            const SizedBox(height: 8),
            if (group.isEmpty)
              Text(
                members.isEmpty
                    ? 'Tutti i giocatori sono in campo.'
                    : 'Nessun altro, per ora.',
                style: TextStyle(color: context.pal.textMuted, fontSize: 15),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in group)
                    _BenchPill(
                      member: m,
                      out: i == 2,
                      onTap: editable
                          ? null
                          : () => openPlayerCard(context, m.id),
                    ),
                ],
              ),
          ],
      ],
    );
  }
}

/// Nella domanda prima di pubblicare: i titolari assenti o senza risposta, per nome.
class _StartersWarning extends StatelessWidget {
  const _StartersWarning(this.members, this.status);
  final List<Member> members;

  /// null = senza risposta.
  final AttendanceStatus? status;

  @override
  Widget build(BuildContext context) {
    final color = context.pal.status(status);
    final one = members.length == 1;
    final what = status == null
        ? 'senza risposta'
        : one
        ? 'assente'
        : 'assenti';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            status == null
                ? Icons.help_outline_rounded
                : Icons.event_busy_rounded,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${one ? 'Titolare' : 'Titolari'} $what',
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
                Text(
                  members.map((m) => m.displayName).join(', '),
                  style: TextStyle(color: context.pal.text),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Un giocatore in panchina, o assente ([out]: in grigio).
class _BenchPill extends StatelessWidget {
  const _BenchPill({required this.member, required this.out, this.onTap});
  final Member member;
  final bool out;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final pill = Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Opacity(
            opacity: out ? .5 : 1,
            child: MemberAvatar(member: member, radius: 14),
          ),
          const SizedBox(width: 8),
          Text(
            [
              member.displayName,
              if (member.fieldPosition != null) member.fieldPosition!,
            ].join(' · '),
            style: TextStyle(
              color: out ? p.textMuted : p.text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return pill;
    // La pillola è bassa: si tocca su un'altezza di 48 punti.
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(widthFactor: 1, heightFactor: 1, child: pill),
        ),
      ),
    );
  }
}

/// "9 Marco Rossi": numero di maglia (se c'è) e nome, come sulle carte in campo.
String _numberAndName(Member m) =>
    [if (m.shirtNumber != null) '${m.shirtNumber}', m.displayName].join(' ');

IconData _setPieceIcon(SetPiece role) => switch (role) {
  SetPiece.rigori => Icons.sports_soccer_rounded,
  SetPiece.punizioni => Icons.gps_fixed_rounded,
  SetPiece.angoliSinistra || SetPiece.angoliDestra => Icons.flag_rounded,
};

/// "Palle inattive": chi batte rigori, punizioni e angoli. Nell'editor (con [onPick])
/// tutti i ruoli, da scegliere tra i titolari; ai giocatori solo quelli assegnati.
class _SetPiecesSection extends StatelessWidget {
  const _SetPiecesSection({
    required this.formation,
    required this.members,
    this.onPick,
  });
  final Formation formation;

  /// I membri attivi, per id: chi non c'è più non compare come battitore.
  final Map<String, Member> members;
  final ValueChanged<SetPiece>? onPick;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final editable = onPick != null;
    final roles = [
      for (final role in SetPiece.values)
        if (editable || members.containsKey(formation.setPieces[role])) role,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Palle inattive'),
        const SizedBox(height: 8),
        if (editable) ...[
          Text(
            'Chi batte si sceglie tra i titolari; lo stesso giocatore può avere '
            'più ruoli. Chi esce dal campo perde i suoi.',
            style: TextStyle(color: p.textMuted, fontSize: 14),
          ),
          const SizedBox(height: 10),
        ],
        AppCard(
          padding: EdgeInsets.zero,
          radius: 14,
          child: Column(
            children: [
              for (final (i, role) in roles.indexed) ...[
                if (i > 0) Divider(height: 1, color: p.border),
                _setPieceTile(context, role),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _setPieceTile(BuildContext context, SetPiece role) {
    final p = context.pal;
    final m = members[formation.setPieces[role]];
    final position = m == null ? null : formation.positionOf(m.id);
    return ListTile(
      leading: IconTile(_setPieceIcon(role), size: 36),
      title: Text(
        role.label,
        style: TextStyle(
          color: p.text,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        m == null ? 'Da scegliere' : [_numberAndName(m), ?position].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: m == null ? p.textMuted : p.textSecondary,
          fontSize: 14,
        ),
      ),
      trailing: onPick == null && m == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (m != null) MemberAvatar(member: m, radius: 14),
                if (onPick != null)
                  Icon(Icons.chevron_right_rounded, color: p.textSecondary),
              ],
            ),
      onTap: onPick == null ? null : () => onPick!(role),
    );
  }
}

/// Chi batte [role], tra i titolari di [formation]: l'id scelto, '' per nessuno, null se
/// annullato.
Future<String?> _pickTaker(
  BuildContext context, {
  required SetPiece role,
  required Formation formation,
  required Map<String, Member> members,
}) {
  final current = formation.setPieces[role];
  // I titolari nell'ordine dei posti, dal portiere all'attacco.
  final starters = [
    for (final (i, slot) in formation.slots.indexed)
      if (members[formation.players[i]] case final m?) (m, slot.label),
  ];
  final title = switch (role) {
    SetPiece.rigori => 'CHI BATTE I RIGORI?',
    SetPiece.punizioni => 'CHI BATTE LE PUNIZIONI?',
    SetPiece.angoliSinistra => 'CHI BATTE GLI ANGOLI DA SINISTRA?',
    SetPiece.angoliDestra => 'CHI BATTE GLI ANGOLI DA DESTRA?',
  };
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) {
      final p = c.pal;
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: .6,
        maxChildSize: .9,
        builder: (c, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                title,
                style: TextStyle(
                  fontFamily: sportFont,
                  fontWeight: FontWeight.w600,
                  fontSize: 22,
                  letterSpacing: .5,
                  color: p.text,
                ),
              ),
            ),
            if (current != null)
              ListTile(
                leading: Icon(Icons.person_remove_rounded, color: p.danger),
                title: const Text('Nessun battitore'),
                subtitle: const Text('Il ruolo resta da scegliere'),
                onTap: () => Navigator.pop(c, ''),
              ),
            if (starters.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Text(
                  'Nessun titolare in campo: schiera prima i giocatori, poi '
                  'scegli chi batte.',
                  style: TextStyle(color: p.textSecondary, fontSize: 15),
                ),
              ),
            for (final (m, position) in starters)
              _ChoiceTile(
                member: m,
                title: _numberAndName(m),
                subtitle: Text(
                  [
                    position,
                    if (formation.setPiecesOf(m.id) case final roles
                        when roles.isNotEmpty)
                      'batte già: ${roles.map((r) => r.short).join(', ')}',
                  ].join(' · '),
                ),
                selected: m.id == current,
                onTap: () => Navigator.pop(c, m.id),
              ),
          ],
        ),
      );
    },
  );
}

/// Un giocatore nei fogli di scelta (chi gioca, chi batte). La scelta di adesso si vede in
/// tutti e due i temi: fondo oro tenue, nome in oro e la spunta (il "selezionato" del tema
/// chiaro era il nero del testo e non si distingueva).
class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.member,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.trailing,
    this.out = false,
  });
  final Member member;
  final String title;
  final Widget subtitle;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailing;

  /// Stasera è assente: in grigio, ma si può scegliere lo stesso.
  final bool out;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListTile(
      leading: Opacity(
        opacity: out ? .5 : 1,
        child: MemberAvatar(member: member, radius: 20),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: subtitle,
      textColor: out ? p.textMuted : null,
      trailing: selected
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (trailing case final t?) ...[t, const SizedBox(width: 4)],
                Icon(
                  Icons.check_circle_rounded,
                  color: p.accentText,
                  semanticLabel: 'Scelta attuale',
                ),
              ],
            )
          : trailing,
      selected: selected,
      selectedColor: p.accentText,
      selectedTileColor: p.accentTint,
      onTap: onTap,
    );
  }
}

/// Restituisce l'id del giocatore scelto, '' per liberare la posizione, null se annullato.
/// Se stasera si gioca sono divisi in chi c'è, chi non ha risposto e chi è assente.
Future<String?> _pickPlayer(
  BuildContext context, {
  required SlotPosition slot,
  required Member? current,
  required List<Member> members,
  required Formation formation,
  required TeamTonight tonight,
}) {
  // Chi è già in questo posto non si sposta.
  bool moves(Member m) =>
      m.id != current?.id && formation.players.containsValue(m.id);
  // Prima chi gioca in quel ruolo, poi in quel reparto, poi gli altri; tra loro chi è ancora
  // libero, poi i più forti.
  int distance(Member m) => m.fieldPosition == slot.label
      ? 0
      : repartoOf(m.fieldPosition) == repartoOf(slot.label)
      ? 1
      : 2;
  final sorted = List.of(members)
    ..sort(
      (a, b) => [
        distance(a) - distance(b),
        (moves(a) ? 1 : 0) - (moves(b) ? 1 : 0),
        (b.overall ?? 0) - (a.overall ?? 0),
        a.displayName.compareTo(b.displayName),
      ].firstWhere((order) => order != 0, orElse: () => 0),
    );
  final split = tonight.split(sorted);
  final groups = <(String?, AttendanceStatus?, List<Member>)>[
    if (split == null)
      (null, null, sorted)
    else ...[
      ('Ci sono', AttendanceStatus.presente, split.here),
      ('Non hanno risposto', null, split.silent),
      ('Assenti', AttendanceStatus.assente, split.absent),
    ],
  ];

  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) {
      final p = c.pal;

      // "ATT · Arrivo alle 21:50 · Esco tardi da lavoro": il ritardo nel suo colore.
      Widget subtitle(Member m) {
        final answer = tonight.answerOf(m.id);
        final late = answer?.status == AttendanceStatus.ritardo;
        final parts = [
          if (m.fieldPosition case final position?) (position, null),
          if (answer != null)
            if (attendanceDetail(answer) case final detail?)
              (detail, late ? p.warning : null),
          if (moves(m)) ('già in campo: verrà spostato', null),
        ];
        return Text.rich(
          TextSpan(
            children: [
              for (final (i, (text, color)) in parts.indexed)
                TextSpan(
                  text: i == 0 ? text : ' · $text',
                  style: TextStyle(color: color),
                ),
            ],
          ),
        );
      }

      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: .6,
        maxChildSize: .9,
        builder: (c, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'CHI GIOCA ${slot.label}?',
                style: TextStyle(
                  fontFamily: sportFont,
                  fontWeight: FontWeight.w600,
                  fontSize: 22,
                  letterSpacing: .5,
                  color: p.text,
                ),
              ),
            ),
            if (current != null)
              ListTile(
                leading: Icon(Icons.person_remove_rounded, color: p.danger),
                title: const Text('Libera la posizione'),
                subtitle: const Text("Il ruolo passa all'IA"),
                onTap: () => Navigator.pop(c, ''),
              ),
            for (final (title, status, group) in groups) ...[
              if (title != null && group.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                  child: AttendanceGroupLabel(
                    title: title,
                    count: group.length,
                    status: status,
                  ),
                ),
              for (final m in group)
                _ChoiceTile(
                  member: m,
                  title: m.displayName,
                  subtitle: subtitle(m),
                  out: status == AttendanceStatus.assente,
                  trailing: m.fieldPosition == slot.label
                      ? Icon(Icons.star_rounded, color: p.accentText)
                      : null,
                  selected: m.id == current?.id,
                  onTap: () => Navigator.pop(c, m.id),
                ),
            ],
          ],
        ),
      );
    },
  );
}

/// Una carta in piedi sul suo posto: i piedi sul punto del campo, più piccola in fondo.
Widget _standing(PitchPerspective pitch, SlotPosition slot, Widget card) {
  final at = pitch.project(slot.x, slot.y);
  final s = PitchPerspective.cardScaleAt(pitch.nearness(slot.y));
  const w = _PitchCard.width, h = _PitchCard.height;
  return Positioned(
    left: at.dx - w * s / 2,
    top: at.dy - (h - 4) * s,
    width: w * s,
    height: h * s,
    child: FittedBox(
      child: SizedBox(width: w, height: h, child: card),
    ),
  );
}

/// Un posto in campo come una mini carta di FC: overall, ruolo, foto e "9 Rossi" (con i
/// colori della carta speciale, se c'è); un posto libero è la carta tratteggiata
/// dell'IA. Il campo è scuro anche nel tema chiaro.
class _PitchCard extends ConsumerWidget {
  const _PitchCard({
    required this.slot,
    required this.member,
    this.presence,
    this.mine = false,
    this.onTap,
  });
  final SlotPosition slot;
  final Member? member;

  /// Nell'editor: se stasera c'è (vedi [_presenceOnPitch]).
  final _Presence? presence;

  /// La carta di chi guarda: più grande, con l'alone d'oro e "TU".
  final bool mine;
  final VoidCallback? onTap;

  static const width = 52.0, height = 70.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = member;
    final label = m == null
        ? slot.label
        : [
            if (m.shirtNumber != null) '${m.shirtNumber}',
            m.displayName.split(' ').last,
          ].join(' ');
    final special = m == null
        ? null
        : ref.watch(activeSpecialCardProvider(m.id));
    final kind = special?.kind;
    final (top, bottom, border, fg) = switch (kind) {
      CardSpecial.neroOro => (
        CardColors.neroOroLight,
        CardColors.neroOro,
        CardColors.gold,
        CardColors.goldText,
      ),
      CardSpecial.blu => (
        CardColors.blue,
        CardColors.blueDeep,
        CardColors.blueRing,
        CardColors.onBlue,
      ),
      null => (
        CardColors.surfaceHigh,
        MilanacColors.black,
        CardColors.tier(tierOf(m?.overall)),
        CardColors.text,
      ),
    };
    final tag = presence?.tag;
    final ring = tag == null ? null : AppPalette.dark.status(presence!.status);
    final name = TextStyle(
      fontFamily: sportFont,
      fontSize: 10,
      fontWeight: FontWeight.w600,
      height: 1.1,
      color: m == null ? MilanacColors.ivory : fg,
    );
    Widget card = m == null
        ? CustomPaint(
            painter: const _DashedCard(),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'IA',
                      style: TextStyle(
                        fontFamily: sportFont,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: MilanacColors.ivory,
                      ),
                    ),
                    Text(label, style: name),
                  ],
                ),
              ),
            ),
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: mine ? MilanacColors.goldLight : ring ?? border,
                width: mine || ring != null ? 2.5 : 1.5,
              ),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [top, bottom],
              ),
              boxShadow: [
                if (mine)
                  BoxShadow(
                    color: MilanacColors.goldLight.withValues(alpha: .55),
                    blurRadius: 14,
                    spreadRadius: 1,
                  ),
                BoxShadow(
                  color: MilanacColors.black.withValues(alpha: .5),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
              child: Column(
                children: [
                  // Overall e ruolo si rimpiccioliscono se non c'è posto.
                  Row(
                    children: [
                      Flexible(
                        flex: 3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            overallWith(m.overall, special)?.toString() ?? '–',
                            style: TextStyle(
                              fontFamily: sportFont,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              height: 1,
                              color: fg,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Flexible(
                        flex: 2,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            slot.label,
                            style: TextStyle(
                              fontFamily: sportFont,
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                              height: 1,
                              color: fg.withValues(alpha: .85),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: Center(
                      child: CardPortrait(member: m, size: 32, special: kind),
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: name,
                  ),
                ],
              ),
            ),
          );
    if (mine) card = _MineOnPitch(child: card);
    if (ring != null) card = _tagged(card, _CardTag(tag!, ring));
    return Semantics(
      button: onTap != null,
      label: m == null
          ? "${slot.label}: ruolo all'IA"
          : [
              '${slot.label}: ${m.displayName}',
              ?presence?.label,
              if (mine) 'sei tu',
            ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: card,
      ),
    );
  }
}

/// La propria carta in campo: un po' più grande, con "TU" sopra. All'apertura batte un colpo
/// solo, perché l'occhio la trovi subito.
class _MineOnPitch extends StatelessWidget {
  const _MineOnPitch({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 600),
    builder: (_, t, child) => Transform.scale(
      scale: 1.12 + .2 * math.sin(math.pi * t),
      alignment: Alignment.bottomCenter,
      child: child,
    ),
    child: _tagged(child, const _CardTag('TU', MilanacColors.goldLight)),
  );
}

/// Se un titolare stasera c'è, sulla sua carta nell'editor: bordo ed etichetta ([tag]) nel
/// colore dello stato e la stessa cosa detta dai lettori di schermo ([label]).
typedef _Presence = ({AttendanceStatus? status, String? tag, String label});

/// null se delle risposte di stasera non si sa niente. Chi è presente non ha etichetta.
_Presence? _presenceOnPitch(TeamTonight tonight, String playerId) {
  if (tonight.answers == null) return null;
  final answer = tonight.answerOf(playerId);
  final status = answer?.status;
  return switch (status) {
    null => (status: status, tag: '?', label: 'non ha risposto'),
    AttendanceStatus.presente => (status: status, tag: null, label: 'presente'),
    AttendanceStatus.ritardo => (
      status: status,
      tag: answer!.arrivalTime,
      label: 'in ritardo, arrivo alle ${answer.arrivalTime}',
    ),
    AttendanceStatus.assente => (
      status: status,
      tag: 'ASSENTE',
      label: 'assente',
    ),
  };
}

/// Una carta in campo con la sua etichetta a cavallo del bordo alto: non copre overall e
/// ruolo.
Widget _tagged(Widget card, _CardTag tag) => Stack(
  clipBehavior: Clip.none,
  fit: StackFit.expand,
  children: [
    card,
    Positioned(top: -8, left: 0, right: 0, child: Center(child: tag)),
  ],
);

/// L'etichetta di una carta in campo: "TU", "21:50", "ASSENTE" o "?".
class _CardTag extends StatelessWidget {
  const _CardTag(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    height: 12,
    padding: const EdgeInsets.symmetric(horizontal: 5),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      // Disegnata a misura fissa, come la carta.
      textScaler: TextScaler.noScaling,
      style: const TextStyle(
        fontFamily: sportFont,
        fontSize: 9,
        fontWeight: FontWeight.w700,
        height: 1.3,
        color: MilanacColors.ink,
      ),
    ),
  );
}

/// La carta tratteggiata di un posto lasciato all'IA.
class _DashedCard extends CustomPainter {
  const _DashedCard();

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(1),
      const Radius.circular(7),
    );
    canvas.drawRRect(
      r,
      Paint()..color = MilanacColors.ink.withValues(alpha: .45),
    );
    final dash = Paint()
      ..color = MilanacColors.ivory.withValues(alpha: .55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in (Path()..addRRect(r)).computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), dash);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCard oldDelegate) => false;
}
