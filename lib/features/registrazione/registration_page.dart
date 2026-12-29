import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/auth/signup_gate.dart';
import '../../core/auth/terms.dart';
import '../../core/clock.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/push/device_tokens.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/async_view.dart';
import '../../shared/gold_loader.dart';
import '../../shared/scene.dart';
import '../../shared/ui.dart';
import '../../shared/wide_layout.dart';
import '../auth/delete_account.dart';
import '../auth/entry_request.dart';
import '../auth/gate_ui.dart';
import '../auth/terms_checkbox.dart';
import '../carta/card_colors.dart';
import '../carta/card_stats.dart';
import '../carta/fut_card.dart';
import '../carta/live_card.dart';
import '../carta/playstyle_ui.dart';
import '../foto/photo_frame.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'registration_repository.dart';

/// Overall proposto a chi si registra, prima che lo regoli sul proprio giocatore.
const registrationStartingOverall = 75;

/// Registrazione in tre passi: i tuoi dati (l'essenziale), la tua foto, il tuo giocatore
/// (nome sulla carta, overall, ruolo, stile, squadra) con la carta che si compone mentre
/// si sceglie. Alla fine il profilo è completo: resta il regolamento da accettare, e
/// appena dentro parte il walkout con la propria carta.
class RegistrationPage extends ConsumerStatefulWidget {
  const RegistrationPage({super.key, this.initialStep = 1});

  /// Passo di partenza (1-3): solo in demo, per provare le schermate.
  final int initialStep;

  @override
  ConsumerState<RegistrationPage> createState() => _RegistrationPageState();
}

class _RegistrationPageState extends ConsumerState<RegistrationPage> {
  late final _pages = PageController(initialPage: _step);

  /// I passi restano gli stessi quando la finestra passa da stretta a larga.
  final _pagesKey = GlobalKey();
  late int _step = AppConfig.isDemo ? (widget.initialStep - 1).clamp(0, 2) : 0;
  bool _saving = false;
  bool _prefilled = false;

  // Passo 1: l'essenziale. La password del club la scrive solo chi non l'ha data
  // creando l'account.
  final _clubPassword = TextEditingController();
  bool _clubHidden = true;
  String? _clubError;
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _birthYear = TextEditingController();

  bool _terms = false;
  final _termsKey = GlobalKey();

  /// Si è provato ad andare avanti senza la casella dei Termini.
  bool _termsMissing = false;

  // Passo 2: la foto caricata (facoltativa: si può mettere anche dopo).
  String? _photoPath;
  bool _uploading = false;

  // Passo 3: il giocatore, come sarà sulla carta.
  final _cardName = TextEditingController();
  final _motto = TextEditingController();
  int _overall = registrationStartingOverall;

  /// Lo stile di gioco (un archetipo), o null se non scelto.
  String? _style;
  Set<Team> _teams = {Team.milanac};
  bool _direttivo = false;
  final _password = TextEditingController();
  bool _hidden = true;

  /// Password rifiutata dal server (sbagliata o troppi tentativi): evidenziata sul campo.
  String? _passwordError;
  final _roles = <DirettivoRole>{};
  String? _position;
  final _number = TextEditingController();
  GamePlatform? _platform;

  @override
  void dispose() {
    _pages.dispose();
    for (final c in [
      _clubPassword,
      _firstName,
      _lastName,
      _cardName,
      _motto,
      _birthYear,
      _password,
      _number,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Nome e cognome dall'account social (es. "Mario Rossi"), se non già inseriti.
  void _prefill(Profile p) {
    if (_prefilled) return;
    _prefilled = true;
    final words = p.displayName.trim().split(RegExp(r'\s+'));
    final apple = ref.read(authRepositoryProvider).appleName;
    _firstName.text =
        p.firstName ?? apple?.first ?? (words.length > 1 ? words.first : '');
    _lastName.text =
        p.lastName ??
        apple?.last ??
        (words.length > 1 ? words.sublist(1).join(' ') : '');
    _cardName.text = p.lastName != null ? p.displayName : '';
    _motto.text = p.motto ?? '';
    if (p.birthYear != null) _birthYear.text = '${p.birthYear}';
    _position = p.fieldPosition;
    _platform = GamePlatform.values.asNameMap()[p.platform];
    if (p.shirtNumber != null) _number.text = '${p.shirtNumber}';
    _photoPath = p.avatarPath;
    // Chi riprende una registrazione lasciata a metà ritrova anche l'overall.
    if (p.overall case final overall?) {
      _overall = overall.clamp(overallMin, overallMax);
    }
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  String? _validateStep(int step) {
    switch (step) {
      case 0:
        switch (ref.read(mySignupGateProvider).value) {
          case SignupStatus.closed:
            return signupsClosedText;
          case SignupStatus.password when _clubPassword.text.isEmpty:
            return 'Scrivi la password del club: te la dà il Direttivo.';
          default:
        }
        if (_firstName.text.trim().isEmpty) return 'Scrivi il tuo nome.';
        if (_lastName.text.trim().isEmpty) return 'Scrivi il tuo cognome.';
        final year = int.tryParse(_birthYear.text.trim());
        if (year == null) return 'Scrivi il tuo anno di nascita.';
        final thisYear = ref.read(clockProvider)().year;
        if (year < 1940 || year > thisYear) {
          return 'Anno di nascita non valido.';
        }
        if (year > thisYear - minimumAge) return tooYoungText;
        if (!_terms && !ref.read(termsAcceptedProvider)) {
          return termsMissingText;
        }
      case 1:
        // La foto è facoltativa; se sta salendo si aspetta che finisca.
        if (_uploading) return 'Aspetta che la foto finisca di caricarsi.';
      case 2:
        final card = _cardName.text.trim();
        if (card.length < 2) return 'Scegli il nome da mettere sulla carta.';
        if (card.length > 14) {
          return 'Il nome sulla carta può avere al massimo 14 caratteri.';
        }
        if (_position == null) return 'Scegli il tuo ruolo in campo.';
        final n = _number.text.trim();
        if (n.isNotEmpty) {
          final v = int.tryParse(n);
          if (v == null || v < 1 || v > 99) {
            return 'Il numero di maglia va da 1 a 99.';
          }
        }
        if (_teams.isEmpty) return 'Scegli la tua squadra.';
        if (_direttivo) {
          if (_password.text.isEmpty) {
            return 'Inserisci la password del Direttivo.';
          }
          if (_roles.isEmpty) return 'Scegli almeno un ruolo nel Direttivo.';
        }
        if (_motto.text.length > 80) return 'Il motto è troppo lungo.';
    }
    return null;
  }

  /// Dice che cosa manca; la casella dei Termini si vede anche in rosso, scorrendo fino a
  /// lei se è sotto i campi.
  void _refuse(String error) {
    if (error == termsMissingText) {
      setState(() => _termsMissing = true);
      if (_termsKey.currentContext case final box?) {
        Scrollable.ensureVisible(box, alignment: .5);
      }
    }
    _toast(error);
  }

  void _next() {
    final error = _validateStep(_step);
    if (error != null) {
      _refuse(error);
      return;
    }
    FocusScope.of(context).unfocus();
    Haptics.light();
    setState(() => _step++);
    _pages.animateToPage(
      _step,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _back() {
    if (_step == 0) return;
    setState(() => _step--);
    _pages.animateToPage(
      _step,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  RegistrationData get _data => RegistrationData(
    firstName: _firstName.text.trim(),
    lastName: _lastName.text.trim(),
    birthYear: int.parse(_birthYear.text.trim()),
    cardName: _cardName.text.trim(),
    motto: _motto.text.trim().isEmpty ? null : _motto.text.trim(),
    teams: _direttivo ? _teams : {_teams.first},
    direttivo: _direttivo,
    direttivoPassword: _password.text,
    // Nell'ordine dell'organigramma, come li mostra il resto dell'app.
    direttivoRoles: [
      for (final r in DirettivoRole.values)
        if (_roles.contains(r)) r,
    ],
    fieldPosition: _position!,
    shirtNumber: int.tryParse(_number.text.trim()),
    platform: _platform,
    clubPassword: _clubPassword.text,
    overall: _overall,
    playStyle: _style,
  );

  Future<void> _complete() async {
    for (final s in [0, 1, 2]) {
      final error = _validateStep(s);
      if (error != null) {
        _refuse(error);
        setState(() => _step = s);
        _pages.jumpToPage(s);
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await ref.read(registrationRepositoryProvider).complete(_data);
    } catch (e) {
      if (!mounted) return;
      if (isClubPasswordError(e)) {
        // Si torna al passo 1, sul campo della password del club.
        setState(() {
          _step = 0;
          _clubError = friendlyRegistrationError(e);
        });
        _pages.jumpToPage(0);
        ref.invalidate(mySignupGateProvider);
      } else if (isDirettivoPasswordError(e)) {
        // Si resta al passo 3, con l'errore sul campo della password.
        setState(() {
          _step = 2;
          _passwordError = friendlyRegistrationError(e);
        });
        _pages.jumpToPage(2);
      }
      _toast(friendlyRegistrationError(e));
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    Haptics.medium();
    if (!mounted) return;
    // Il router porta al regolamento appena il profilo riletto risulta completo, senza
    // aspettare il tempo reale; in demo andiamo noi.
    ref.invalidate(profileProvider);
    if (AppConfig.isDemo) context.go('/regolamento/accetta');
  }

  void _retryProfile() {
    ref.invalidate(profileProvider);
    ref.invalidate(entryRefusedProvider);
  }

  /// Profilo non ancora caricato: spinner, oppure l'errore con Riprova (anche mentre si
  /// riprova da soli) invece di uno spinner senza fine.
  Widget _profileState(AsyncValue<Profile?> state) {
    if (state.hasError) {
      return ErrorRetry(
        message: friendlyError(
          state.error!,
          action: 'Caricamento del profilo non riuscito',
        ),
        onRetry: _retryProfile,
      );
    }
    final refused = ref.watch(entryRefusedProvider);
    if (state.isLoading || refused.isLoading) {
      return const Center(child: GoldLoader());
    }
    // Il profilo manca perché il Direttivo ha detto di no.
    if (refused.value ?? false) return const EntryRefused();
    return ErrorRetry(
      message: 'Profilo non trovato: riprova, oppure esci e rientra.',
      onRetry: _retryProfile,
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(profileProvider);
    final profile = profileState.value;
    if (profile != null) _prefill(profile);
    final waiting =
        profile == null &&
        (ref.watch(hasAccountProvider) || profileState.hasError);

    // Indietro di Android: al passo precedente (dal primo esce come sempre).
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: gateAppBar(
          title: 'REGISTRAZIONE',
          automaticallyImplyLeading: false,
          leading: _step > 0
              ? BackArrow(onPressed: _back)
              : AppConfig.isDemo
              ? null
              // Dal primo passo si torna all'accesso (uscendo dall'account).
              : BackArrow(
                  tooltip: 'Torna all\'accesso',
                  onPressed: () => logout(ref),
                ),
          actions: [
            if (!waiting)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(
                    'Passo ${_step + 1} di 3',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.dark.textMuted,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: waiting
            ? _profileState(profileState)
            // Lo spazio rimasto, che la tastiera riduce: decide quanto è grande la carta.
            : LayoutBuilder(
                builder: (context, box) => _form(profile, box.maxHeight),
              ),
      ),
    );
  }

  Widget _form(Profile? profile, double height) {
    final wide = isWideLayout(context);
    // Sola al centro finché è lei la protagonista; al passo 3 accanto ai dati che cambiano;
    // con la tastiera aperta (o su uno schermo basso) una fascia stretta.
    final cardWidth = height < 530
        ? 34.0
        : _step == 2 || height < 640
        ? 96.0
        : 132.0;
    final member = _previewMember(profile);
    // Nella fascia stretta la carta è troppo piccola da toccare: c'è il pulsante sotto.
    final card = _card(
      member,
      tappable: _step == 1 && (wide || cardWidth > 34),
    );
    final pages = PageView(
      key: _pagesKey,
      controller: _pages,
      physics: const NeverScrollableScrollPhysics(),
      children: [_stepWho(), _stepPhoto(), _stepPlayer()],
    );
    return Column(
      children: [
        _StepHeader(step: _step),
        if (!wide) _CardStrip(member: member, card: card, width: cardWidth),
        Expanded(
          child: !wide
              ? pages
              // Schermo largo: la carta sta ferma a sinistra, i campi scorrono accanto.
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 840),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 28, 8, 0),
                          // Si stringe da sola se la tastiera lascia poca altezza.
                          child: SizedBox(
                            width: 248,
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: card,
                            ),
                          ),
                        ),
                        Expanded(child: pages),
                      ],
                    ),
                  ),
                ),
        ),
        BottomActionBar(
          child: Row(
            children: [
              if (_step > 0) ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : _back,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    // Testo grande su un telefono stretto: non va a capo a metà parola.
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Indietro'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: 2,
                child: PrimaryButton(
                  label: _step < 2 ? 'Avanti' : 'Completa la registrazione',
                  fontSize: 16,
                  busy: _saving,
                  onPressed: _step < 2 ? _next : _complete,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// La carta come sarà. A ogni passo un riflesso le passa sopra; a quello della foto basta
  /// toccarla per sceglierla.
  Widget _card(Member member, {required bool tappable}) {
    final card = LiveCard(
      key: ValueKey(_step),
      child: FutCard(member: member),
    );
    if (!tappable) return card;
    return MergeSemantics(
      child: Semantics(
        button: true,
        label: 'Scegli la foto',
        child: GestureDetector(
          onTap: _uploading || _saving ? null : _pickPhoto,
          child: Stack(
            children: [
              card,
              Positioned(
                right: 0,
                bottom: 12,
                child: _PhotoBadge(uploading: _uploading),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _frame(int step, List<Widget> children) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      // Tutti i campi costruiti, anche quelli sotto: con la carta fissa se ne vedono meno, e
      // "Avanti" della tastiera deve trovare il prossimo.
      child: SingleChildScrollView(
        key: ValueKey('step-$step'),
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );

  Widget _stepWho() {
    final gate = ref.watch(mySignupGateProvider).value;
    return _frame(1, [
      if (gate == SignupStatus.closed) ...[
        const _GateNotice(signupsClosedText),
        const SizedBox(height: 16),
      ] else if (gate == SignupStatus.password || _clubError != null) ...[
        LabeledField(
          label: 'Password del club',
          help: 'Te la dà il Direttivo: serve una volta sola, per entrare nel club.',
          child: TextField(
            controller: _clubPassword,
            obscureText: _clubHidden,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            onChanged: (_) {
              if (_clubError != null) setState(() => _clubError = null);
            },
            decoration: InputDecoration(
              errorText: _clubError,
              errorMaxLines: 3,
              suffixIcon: ShowPasswordButton(
                hidden: _clubHidden,
                onPressed: () => setState(() => _clubHidden = !_clubHidden),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
      ],
      const _Legend(
        'Chi sei?',
        text:
            'Nome, cognome e anno di nascita li vede solo il Direttivo. Il nome '
            'con cui compari nel club lo scegli tra poco, sulla tua carta.',
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: LabeledField(
              label: 'Nome',
              child: TextField(
                controller: _firstName,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.givenName],
                textInputAction: TextInputAction.next,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: LabeledField(
              label: 'Cognome',
              child: TextField(
                controller: _lastName,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.familyName],
                textInputAction: TextInputAction.next,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      LabeledField(
        label: 'Anno di nascita',
        child: TextField(
          controller: _birthYear,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _next(),
          decoration: const InputDecoration(hintText: 'Es. 1998'),
        ),
      ),
      const SizedBox(height: 8),
      // Chi ha creato l'account con l'email l'ha già spuntata.
      if (!ref.watch(termsAcceptedProvider))
        TermsCheckbox(
          key: _termsKey,
          value: _terms,
          error: _termsMissing && !_terms,
          onChanged: (on) => setState(() => _terms = on),
        ),
      const SizedBox(height: 8),
      const _Help(
        'Poi la tua foto e il tuo giocatore: la carta si riempie passo dopo passo.',
      ),
      const DeleteAccountButton(),
    ]);
  }

  /// Sceglie la foto dalla galleria, la fa inquadrare e la carica subito (prima della
  /// fine della registrazione: dopo si passa al regolamento).
  Future<void> _pickPhoto() async {
    final me = ref.read(profileProvider).value;
    if (me == null) return;
    final jpeg = await pickCardPhoto(context);
    if (jpeg == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final path = await ref
          .read(rosaRepositoryProvider)
          .uploadPhoto(me.id, jpeg, previous: _photoPath);
      if (mounted) setState(() => _photoPath = path);
      Haptics.confirm();
    } catch (e) {
      if (mounted) _toast(friendlyError(e, action: 'Foto non caricata'));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Widget _stepPhoto() => _frame(2, [
    const _Legend(
      'La tua foto',
      text:
          'Una foto vera dalla galleria: va sulla tua carta, nella rosa e in '
          'chat. Inquadra viso e spalle. Puoi cambiarla quando vuoi dalle '
          'Impostazioni.',
    ),
    Center(
      child: FilledButton.icon(
        key: const ValueKey('scegli-foto'),
        onPressed: _uploading || _saving ? null : _pickPhoto,
        icon: _uploading
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.photo_library_rounded),
        label: Text(
          _photoPath == null ? 'Scegli dalla galleria' : 'Cambia foto',
        ),
      ),
    ),
    const SizedBox(height: 12),
    _Help(
      _photoPath == null
          ? 'Se ora non ce l\'hai vai avanti: la carichi dopo, e intanto sulla '
                'carta c\'è l\'omino del club.'
          : 'Eccola sulla tua carta.',
    ),
    const SizedBox(height: 8),
    const _Help(
      'Quando entri nel club, per togliere lo sfondo la foto passa per qualche secondo da un '
      'server esterno, che non la conserva.',
    ),
  ]);

  /// La carta come sarà, con quello che è stato scelto finora.
  Member _previewMember(Profile? profile) => Member(
    id: profile?.id ?? 'anteprima',
    displayName: _cardName.text.trim().isEmpty
        ? 'IL TUO NOME'
        : _cardName.text.trim(),
    role: ClubRole.giocatore,
    joinedAt: DateTime.now(),
    teams: _teams,
    overall: _overall,
    fieldPosition: _position,
    shirtNumber: int.tryParse(_number.text.trim()),
    playStyle: _style,
    platform: _platform,
    avatarPath: _photoPath,
  );

  void _setOverall(int value) {
    final next = value.clamp(overallMin, overallMax);
    if (next != _overall) setState(() => _overall = next);
  }

  Widget _stepPlayer() {
    return _frame(3, [
      const _Legend(
        'Il tuo giocatore',
        text:
            'È la tua carta nel club: si compone mentre scegli nome, overall e '
            'ruolo.',
      ),
      LabeledField(
        label: 'Nome sulla maglia e sulla carta',
        help: 'È il nome con cui compari nella rosa e in chat.',
        child: TextField(
          controller: _cardName,
          maxLength: 14,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Es. ROSSI, IL DIAVOLO, MARIO10',
          ),
        ),
      ),
      const SizedBox(height: 14),
      _OverallField(value: _overall, onChanged: _setOverall),
      const SizedBox(height: 18),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: LabeledField(
              label: 'Ruolo in campo',
              child: DropdownButtonFormField<String>(
                initialValue: _position,
                isExpanded: true,
                hint: const Text('Scegli'),
                items: [
                  for (final p in fieldPositions)
                    DropdownMenuItem(
                      value: p,
                      child: Text(
                        positionLabel(p),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _position = v),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: LabeledField(
              label: 'Numero',
              child: TextField(
                controller: _number,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 18),
      const _SmallLabel('Stile di gioco (facoltativo)'),
      const SizedBox(height: 2),
      const _Help(
        'L\'archetipo del tuo giocatore. Statistiche e PlayStyle li aggiungi '
        'dopo, dalla tua carta.',
      ),
      ArchetypePicker(
        selected: _style,
        onChanged: (name) => setState(() => _style = name),
      ),
      const SizedBox(height: 24),
      _Legend(
        'In quale squadra giochi?',
        text: _direttivo ? 'Chi è del Direttivo può stare in entrambe.' : null,
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, t) in Team.values.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: _TeamCard(
                team: t,
                selected: _teams.contains(t),
                onTap: () => setState(() {
                  if (!_direttivo) {
                    _teams = {t};
                    return;
                  }
                  final next = {..._teams};
                  next.contains(t) ? next.remove(t) : next.add(t);
                  if (next.isNotEmpty) _teams = next;
                }),
              ),
            ),
          ],
        ],
      ),
      const SizedBox(height: 18),
      const _SmallLabel('Entri come'),
      const SizedBox(height: 8),
      SegmentedTabs(
        labels: const ['Giocatore', 'Direttivo'],
        selected: _direttivo ? 1 : 0,
        onSelected: (i) => setState(() {
          _direttivo = i == 1;
          if (!_direttivo) _teams = {_teams.first};
        }),
      ),
      const SizedBox(height: 8),
      const _Help(
        'Per il Direttivo serve la sua password. Poi ti deve accettare chi c\'è già.',
      ),
      if (_direttivo) ...[
        const SizedBox(height: 14),
        LabeledField(
          label: 'Password del Direttivo',
          child: TextField(
            controller: _password,
            obscureText: _hidden,
            onChanged: (_) {
              if (_passwordError != null) setState(() => _passwordError = null);
            },
            decoration: InputDecoration(
              errorText: _passwordError,
              errorMaxLines: 3,
              suffixIcon: ShowPasswordButton(
                hidden: _hidden,
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        const _SmallLabel('Ruoli nel Direttivo'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in DirettivoRole.values)
              ChoicePill(
                label: r.label,
                selected: _roles.contains(r),
                onTap: () => setState(
                  () => _roles.contains(r) ? _roles.remove(r) : _roles.add(r),
                ),
              ),
          ],
        ),
      ],
      const SizedBox(height: 18),
      const _SmallLabel('Piattaforma'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final p in GamePlatform.values)
            ChoicePill(
              label: p.label,
              selected: _platform == p,
              onTap: () =>
                  setState(() => _platform = _platform == p ? null : p),
            ),
        ],
      ),
      const SizedBox(height: 8),
      const _Help(
        'Con la piattaforma ricevi gli avvisi sugli aggiornamenti di console e gioco.',
      ),
      const SizedBox(height: 18),
      LabeledField(
        label: 'Il tuo motto (facoltativo)',
        help: 'Compare sotto la tua carta.',
        child: TextField(
          controller: _motto,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
        ),
      ),
    ]);
  }
}

/// La carta che si compone, sempre in vista sopra ai campi, davanti allo stadio come nella
/// pagina di accesso. Quando non è sola accanto si leggono nome, ruolo e overall.
class _CardStrip extends StatelessWidget {
  const _CardStrip({
    required this.member,
    required this.card,
    required this.width,
  });
  final Member member;
  final Widget card;

  /// Quanto è larga la carta.
  final double width;

  @override
  Widget build(BuildContext context) {
    final alone = width > 96;
    final small = width < 96;
    final position = member.fieldPosition;
    final role = position == null
        ? 'Ruolo da scegliere'
        : _positionNames[position] ?? position;
    const shadows = [Shadow(blurRadius: 12, color: Colors.black)];
    return Stack(
      children: [
        Positioned.fill(child: StadiumBackdrop(centered: alone)),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: small ? 4 : 10,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(width: width, child: card),
                if (!alone) ...[
                  SizedBox(width: small ? 10 : 16),
                  Expanded(
                    // La carta si legge già da sola: qui sarebbe detto due volte.
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Il nome si legge sempre intero: è quello che si sta scrivendo.
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              member.displayName.toUpperCase(),
                              style: TextStyle(
                                fontFamily: sportFont,
                                fontSize: small ? 16 : 22,
                                fontWeight: FontWeight.w600,
                                color: HeroText.accent,
                                shadows: shadows,
                              ),
                            ),
                          ),
                          Text(
                            small ? '${member.overall} · $role' : role,
                            maxLines: small ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: small ? 13 : 15,
                              color: HeroText.primary,
                              shadows: shadows,
                            ),
                          ),
                          if (!small)
                            Text(
                              'Overall ${member.overall}',
                              style: const TextStyle(
                                fontSize: 15,
                                color: HeroText.primary,
                                shadows: shadows,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Il segno sulla carta: toccala per mettere la foto.
class _PhotoBadge extends StatelessWidget {
  const _PhotoBadge({required this.uploading});
  final bool uploading;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: MilanacColors.gold,
      shape: BoxShape.circle,
      border: Border.all(color: Scene.fondo, width: 3),
    ),
    child: SizedBox.square(
      dimension: 44,
      child: uploading
          ? const Center(
              child: GoldLoader(size: 20, color: MilanacColors.black),
            )
          : const Icon(
              Icons.add_a_photo_rounded,
              size: 20,
              color: MilanacColors.black,
            ),
    ),
  );
}

/// Ruolo in campo per esteso, come nel menu ("ATT · Attaccante").
String positionLabel(String position) {
  final name = _positionNames[position];
  return name == null ? position : '$position · $name';
}

const _positionNames = {
  'POR': 'Portiere',
  'DC': 'Difensore centrale',
  'TD': 'Terzino destro',
  'TS': 'Terzino sinistro',
  'CDC': 'Centrocampista difensivo',
  'CC': 'Centrocampista centrale',
  'COC': 'Centrocampista offensivo',
  'ED': 'Esterno destro',
  'ES': 'Esterno sinistro',
  'AD': 'Ala destra',
  'AS': 'Ala sinistra',
  'ATT': 'Attaccante',
};

/// I tre passi sotto la barra in alto: fatti, attuale, da fare.
class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.step});
  final int step;

  static const _titles = ['I tuoi dati', 'La tua foto', 'Il tuo giocatore'];

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SubHeader(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: i < step
                          ? p.chipBorder
                          : i == step
                          ? p.accentText
                          : p.borderStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _titles[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == step ? FontWeight.w700 : FontWeight.w400,
                      color: i < step
                          ? p.textSecondary
                          : i == step
                          ? p.text
                          : p.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Titolo del passo (Oswald) con una riga di spiegazione.
class _Legend extends StatelessWidget {
  const _Legend(this.title, {this.text});
  final String title;
  final String? text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GateTitle(title),
        if (text != null) ...[
          const SizedBox(height: 4),
          Text(
            text!,
            style: TextStyle(
              color: context.pal.textMuted,
              fontSize: 14,
              height: 1.35,
            ),
          ),
        ],
      ],
    ),
  );
}

class _SmallLabel extends StatelessWidget {
  const _SmallLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: context.pal.textSecondary,
    ),
  );
}

class _Help extends StatelessWidget {
  const _Help(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(fontSize: 13, color: context.pal.textMuted));
}

/// Scheda di una squadra: scelta con il bordo e la spunta in oro.
class _TeamCard extends StatelessWidget {
  const _TeamCard({
    required this.team,
    required this.selected,
    required this.onTap,
  });
  final Team team;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final radius = BorderRadius.circular(14);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? (p.isDark ? p.hero : p.accentTint) : p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? p.accent : p.borderStrong,
            width: selected ? 2 : 1.5,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        team.label,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        team == Team.milanac
                            ? 'Prima squadra'
                            : 'Seconda squadra',
                        style: TextStyle(fontSize: 14, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: p.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: p.onAccent,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// L'overall dichiarato da chi entra: meno e più per il valore esatto, la barra per
/// spostarsi in fretta. Stesso intervallo della carta (lo slider del Direttivo).
class _OverallField extends StatelessWidget {
  const _OverallField({required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final tier = tierOf(value);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SmallLabel('Overall'),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton.outlined(
                tooltip: 'Abbassa l\'overall',
                onPressed: value > overallMin
                    ? () {
                        Haptics.tap();
                        onChanged(value - 1);
                      }
                    : null,
                icon: const Icon(Icons.remove_rounded),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '$value',
                      key: const ValueKey('overall-valore'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: sportFont,
                        fontSize: 36,
                        fontWeight: FontWeight.w600,
                        height: 1.1,
                        color: p.text,
                      ),
                    ),
                    // Il livello della carta a parole, con il suo colore: si legge
                    // anche quando la carta è scorsa via.
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: CardColors.tier(tier),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Carta ${tier.label}',
                          key: const ValueKey('overall-livello'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton.outlined(
                tooltip: 'Alza l\'overall',
                onPressed: value < overallMax
                    ? () {
                        Haptics.tap();
                        onChanged(value + 1);
                      }
                    : null,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('overall'),
            value: value.toDouble(),
            min: overallMin.toDouble(),
            max: overallMax.toDouble(),
            divisions: overallMax - overallMin,
            label: '$value',
            onChanged: (v) => onChanged(v.round()),
          ),
          const _Help(
            'È l\'overall del tuo giocatore in Pro Clubs. Il Direttivo lo vede e '
            'può correggerlo.',
          ),
        ],
      ),
    );
  }
}

/// Avviso in testa al primo passo (iscrizioni chiuse).
class _GateNotice extends StatelessWidget {
  const _GateNotice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surfaceHigher,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.importantBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline_rounded, size: 20, color: p.accentText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: p.text, fontSize: 15, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
