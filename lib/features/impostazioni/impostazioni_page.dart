import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_version.dart';
import '../../core/appearance.dart';
import '../../core/auth/auth_repository.dart';
import '../../core/auth/notify_prefs.dart';
import '../../core/auth/providers.dart';
import '../../core/auth/signup_gate.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/haptics.dart';
import '../../core/push/alerts.dart';
import '../../core/push/browser_notifications.dart';
import '../../core/push/device_tokens.dart';
import '../../core/push/phone_notifications.dart';
import '../../core/push/push_service.dart';
import '../../core/theme.dart';
import '../../shared/app_shell.dart';
import '../../shared/gold_loader.dart';
import '../../shared/member_photo.dart';
import '../../shared/ui.dart';
import '../../shared/update_card.dart';
import '../auth/gate_ui.dart';
import '../carta/carta_page.dart';
import '../chat/chat_repository.dart' show blockedMembersProvider;
import '../foto/photo_upload.dart';
import '../intro/intro_settings.dart';
import '../intro/intro_state.dart';
import '../moderazione/blocked_page.dart';
import '../privacy/privacy_page.dart';
import '../registrazione/registration_repository.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';

/// Impostazioni (dal profilo, a schermo intero): profilo, notifiche, aspetto e account.
class ImpostazioniPage extends ConsumerStatefulWidget {
  const ImpostazioniPage({super.key, this.initialSection});

  /// Sezione da portare in vista all'apertura: "notifiche" (campanella della Home).
  final String? initialSection;

  @override
  ConsumerState<ImpostazioniPage> createState() => _ImpostazioniPageState();
}

class _ImpostazioniPageState extends ConsumerState<ImpostazioniPage> {
  final _notifiche = GlobalKey();
  final _aspetto = GlobalKey();

  /// Preferenze appena toccate, mostrate subito mentre si salvano.
  NotifyPrefs? _pendingPrefs;
  bool _deleting = false;

  /// L'interruttore delle notifiche nel browser è appena stato toccato.
  bool _browserBusy = false;

  @override
  void initState() {
    super.initState();
    // Il permesso può essere cambiato dalle impostazioni del browser mentre si era via.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(browserNotificationsProvider.notifier).refresh();
    });
    final key = switch (widget.initialSection) {
      'notifiche' => _notifiche,
      'aspetto' => _aspetto,
      _ => null,
    };
    if (key != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = key.currentContext;
        if (target == null || !mounted) return;
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// La tua foto: cambiala (galleria e inquadratura) o toglila.
  Future<void> _photo(Member member) async {
    if (member.avatarPath == null) {
      await changeMemberPhoto(context, ref, memberId: member.id);
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Scegli un\'altra foto'),
              onTap: () => Navigator.of(context).pop('cambia'),
            ),
            ListTile(
              leading: const Icon(Icons.hide_image_rounded),
              title: const Text('Togli la foto'),
              subtitle: const Text('Sulla carta torna la sagoma grigia'),
              onTap: () => Navigator.of(context).pop('togli'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'cambia') {
      await changeMemberPhoto(
        context,
        ref,
        memberId: member.id,
        previous: member.avatarPath,
      );
      return;
    }
    try {
      await ref.read(rosaRepositoryProvider).removePhoto(member);
      Haptics.light();
      if (mounted) _toast('Foto tolta.');
    } catch (e) {
      if (mounted) _toast(friendlyError(e, action: 'Foto non tolta'));
    }
  }

  Future<void> _setNotify(
    NotifyPrefs current,
    NotifyCategory c,
    bool on,
  ) async {
    final next = current.set(c, on);
    setState(() => _pendingPrefs = next);
    try {
      await ref.read(notifyPrefsRepositoryProvider).save(next);
    } catch (e) {
      if (!mounted) return;
      setState(() => _pendingPrefs = null);
      _toast(friendlyError(e, action: 'Preferenze non salvate'));
    }
  }

  Future<void> _changePassword() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _PasswordDialog(title: 'Cambia password'),
    );
    if (result == null || !mounted) return;
    try {
      await ref.read(authRepositoryProvider).updatePassword(result.$2);
      if (mounted) _toast('Password aggiornata.');
    } catch (e) {
      if (mounted) _toast(friendlyAuthError(e));
    }
  }

  Future<void> _changeDirettivoPassword() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _PasswordDialog(
        title: 'Password del Direttivo',
        askCurrent: true,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await ref
          .read(registrationRepositoryProvider)
          .changeDirettivoPassword(result.$1, result.$2);
      if (mounted) _toast('Password del Direttivo aggiornata.');
    } catch (e) {
      if (mounted) _toast(friendlyRegistrationError(e));
    }
  }

  /// Approvazione dei nuovi iscritti: spegnendola si entra con la sola password.
  Future<void> _setApproval(bool on) async {
    try {
      await ref.read(signupGateRepositoryProvider).setApproval(on);
      ref.invalidate(signupApprovalProvider);
      if (mounted) {
        _toast(
          on ? 'I nuovi giocatori entrano dopo che il Direttivo li accetta.' : 'I nuovi giocatori entrano subito con la password di iscrizione.',
        );
      }
    } catch (e) {
      if (mounted) _toast(friendlyError(e, action: 'Impostazione non salvata'));
    }
  }

  /// Password di iscrizione al club: il Direttivo la imposta, la cambia o chiude le
  /// iscrizioni togliendola.
  Future<void> _changeSignupPassword() async {
    final set = ref.read(signupStatusProvider).value == SignupStatus.password;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _SignupPasswordDialog(alreadySet: set),
    );
    if (result == null || !mounted) return;
    try {
      await ref.read(signupGateRepositoryProvider).setPassword(result);
      ref.invalidate(signupStatusProvider);
      if (mounted) {
        _toast(
          result.isEmpty
              ? 'Iscrizioni chiuse: nessuno può creare un account.'
              : 'Password di iscrizione salvata: dalla ai nuovi a voce.',
        );
      }
    } catch (e) {
      if (mounted) _toast(friendlyRegistrationError(e));
    }
  }

  Future<void> _deleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        // Testo lungo: sui telefoni piccoli scorre.
        scrollable: true,
        title: const Text('Eliminare il tuo account?'),
        content: const Text(deleteAccountText),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(c).colorScheme.error,
              foregroundColor: Theme.of(c).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      // Dopo l'eliminazione la sessione si chiude e il router porta al login.
      await ref.read(authRepositoryProvider).deleteAccount();
    } catch (e) {
      if (mounted) {
        _toast(friendlyError(e, action: 'Eliminazione non riuscita'));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _setBrowserPush(bool on) async {
    // Senza attese prima: il browser mostra la richiesta del permesso solo dentro al clic.
    final notifications = ref.read(browserNotificationsProvider.notifier);
    final change = on
        ? notifications.turnOn()
        : notifications.turnOff().then<String?>((_) => null);
    setState(() => _browserBusy = true);
    final error = await change;
    if (!mounted) return;
    setState(() => _browserBusy = false);
    if (error != null) showAppMessage(error);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final me = ref.watch(profileProvider).value;
    final rosa = ref.watch(rosaProvider);
    final browserPush = ref.watch(browserNotificationsProvider);
    final phonePush = ref.watch(phoneNotificationsProvider);
    final alerts = ref.watch(alertsProvider);
    final member = me == null
        ? null
        : rosa.value?.where((m) => m.id == me.id).firstOrNull;
    final prefs = _pendingPrefs ?? me?.notifyPrefs ?? const NotifyPrefs();
    final appearance = ref.watch(appearanceProvider);

    // Aperte come unica pagina (con un link): indietro porta al profilo, da cui si
    // arriva qui, invece di chiudere l'app.
    return PopScope(
      canPop: !(ModalRoute.of(context)?.isFirst ?? false),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/profilo');
      },
      child: Scaffold(
        appBar: gateAppBar(
          title: 'IMPOSTAZIONI',
          divider: true,
          leading: BackArrow(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/profilo'),
          ),
        ),
        body: ContentWidth(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _GroupLabel('Profilo', first: true),
                _Group(
                  children: [
                    if (member == null)
                      _ProfileLoading(
                        failed: rosa.hasError,
                        onRetry: () => ref.invalidate(rosaProvider),
                      )
                    else ...[
                      _Row(
                        title: 'Dati personali',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => _PersonalDataPage(member: member),
                          ),
                        ),
                      ),
                      _Row(
                        title: 'La tua foto',
                        detail: member.avatarPath == null
                            ? 'Non ancora caricata'
                            : null,
                        trailing: _PhotoThumb(member),
                        onTap: () => _photo(member),
                      ),
                      _Row(
                        title: 'La tua carta',
                        detail: cardSummary(member),
                        onTap: () => showCardEditor(context, member),
                      ),
                    ],
                  ],
                ),
                _GroupLabel('Notifiche', key: _notifiche),
                _Group(
                  children: [
                    // Solo nella web app: sui telefoni le notifiche sono quelle del sistema.
                    if (kIsWeb || browserPush != BrowserPushStatus.unsupported)
                      SwitchListTile(
                        value: browserPush == BrowserPushStatus.on,
                        onChanged:
                            me == null ||
                                _browserBusy ||
                                !(browserPush == BrowserPushStatus.on ||
                                    browserPush == BrowserPushStatus.off)
                            ? null
                            : _setBrowserPush,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                        title: const Text(
                          'Notifiche in questo browser',
                          style: TextStyle(fontSize: 16),
                        ),
                        subtitle: Text(
                          browserPushHint(browserPush),
                          style: TextStyle(fontSize: 14, color: p.textMuted),
                        ),
                      ),
                    if (phonePush == PhoneNotificationStatus.ask ||
                        phonePush == PhoneNotificationStatus.off)
                      _PhoneRemindersOff(
                        canAsk: phonePush == PhoneNotificationStatus.ask,
                      ),
                    for (final c in NotifyCategory.values)
                      SwitchListTile(
                        value: prefs.isOn(c),
                        onChanged: me == null
                            ? null
                            : (on) => _setNotify(prefs, c, on),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                        title: Text(
                          c.label,
                          style: const TextStyle(fontSize: 16),
                        ),
                        subtitle: switch (c) {
                          NotifyCategory.presenze => Text(
                            attendanceReminderHint(alerts),
                            style: TextStyle(fontSize: 14, color: p.textMuted),
                          ),
                          NotifyCategory.partite => Text(
                            matchReminderHint(alerts),
                            style: TextStyle(fontSize: 14, color: p.textMuted),
                          ),
                          _ => null,
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    alwaysOnHint(alerts, direttivo: me?.isDirettivo ?? false),
                    style: TextStyle(color: p.textMuted, fontSize: 14),
                  ),
                ),
                _GroupLabel('Aspetto', key: _aspetto),
                SegmentedTabs(
                  labels: [for (final a in Appearance.values) a.label],
                  selected: appearance.index,
                  onSelected: (i) => ref
                      .read(appearanceProvider.notifier)
                      .set(Appearance.values[i]),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Automatico segue il tema chiaro o scuro del telefono.',
                    style: TextStyle(color: p.textMuted, fontSize: 14),
                  ),
                ),
                const SizedBox(height: 8),
                _Group(
                  children: [
                    SwitchListTile(
                      title: const Text('Vibrazioni'),
                      subtitle: const Text(
                        'Ai tocchi, ai gol, alle presenze e alle conferme.',
                      ),
                      value: ref.watch(vibrationsProvider),
                      onChanged: (on) =>
                          ref.read(vibrationsProvider.notifier).set(on),
                    ),
                    _Row(
                      title: 'Intro del club',
                      detail: ref.watch(introFrequencyProvider).value?.label,
                      onTap: () => showIntroSettings(context, ref),
                    ),
                  ],
                ),
                const _GroupLabel('Account'),
                _Group(
                  children: [
                    _Row(title: 'Cambia password', onTap: _changePassword),
                    if (me?.isDirettivo ?? false) ...[
                      _Row(
                        title: 'Password del Direttivo',
                        onTap: _changeDirettivoPassword,
                      ),
                      _Row(
                        title: 'Password di iscrizione',
                        detail: switch (ref.watch(signupStatusProvider).value) {
                          SignupStatus.password => 'Impostata',
                          SignupStatus.closed => 'Iscrizioni chiuse',
                          SignupStatus.open => 'Non richiesta',
                          null => null,
                        },
                        onTap: _changeSignupPassword,
                      ),
                      // Con un database prima della 0044 la voce non c'è.
                      if (ref.watch(signupApprovalProvider).value
                          case final approval?)
                        SwitchListTile(
                          title: const Text('Approvazione dei nuovi iscritti'),
                          subtitle: Text(
                            approval
                                ? 'Chi si iscrive come giocatore entra solo dopo '
                                      'che un membro del Direttivo lo accetta.'
                                : 'Chi ha la password di iscrizione entra subito, '
                                      'senza aspettare il Direttivo.',
                          ),
                          value: approval,
                          onChanged: _setApproval,
                        ),
                    ],
                    _Row(
                      title: 'Persone bloccate',
                      trailing: switch (ref
                          .watch(blockedMembersProvider)
                          .value
                          ?.length) {
                        null || 0 => null,
                        final n => Text(
                          '$n',
                          style: TextStyle(fontSize: 14, color: p.textMuted),
                        ),
                      },
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const BlockedMembersPage(),
                        ),
                      ),
                    ),
                    _Row(
                      title: 'Privacy',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PrivacyPage(),
                        ),
                      ),
                    ),
                  ],
                ),
                // In demo non c'è un account da cui uscire.
                if (!AppConfig.isDemo) ...[
                  const SizedBox(height: 16),
                  const LogoutTile(),
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton(
                      onPressed: _deleting ? null : _deleteAccount,
                      style: TextButton.styleFrom(foregroundColor: p.danger),
                      child: _deleting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: GoldLoader(size: 18),
                            )
                          : const Text('Elimina il mio account'),
                    ),
                  ),
                ],
                const UpdateCard(padding: EdgeInsets.only(top: 16)),
                if (ref.watch(appVersionProvider) case final version?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      'Versione $version',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: p.textMuted),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Non siamo affiliati a squadre, giochi, console o tornei: nomi e '
                    'marchi sono dei rispettivi proprietari.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: p.textMuted),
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

/// Che cosa succede eliminando il proprio account: le stesse cose scritte nella privacy e in
/// `sito/elimina-account.html`, e quelle che fa davvero `erase_account` nel database.
const deleteAccountText =
    'Cancelliamo per sempre l\'account, il profilo con la foto e la carta, le presenze e tutto '
    'quello che hai scritto in chat, foto e vocali compresi. Spariscono anche i messaggi '
    'automatici su di te.\n\n'
    'Eventi, risultati e formazioni del club restano, senza dire che li hai creati tu.\n\n'
    'Per rientrare dovrai iscriverti di nuovo.';

/// Riassunto della carta: "CC · n. 10 · PS5".
String cardSummary(Member m) => [
  ?m.fieldPosition,
  if (m.shirtNumber != null) 'n. ${m.shirtNumber}',
  if (m.platform != null)
    switch (m.platform!) {
      GamePlatform.ps5 => 'PS5',
      GamePlatform.xbox => 'Xbox',
      GamePlatform.pc => 'PC',
    },
].join(' · ');

/// Etichetta di un gruppo (PROFILO, NOTIFICHE, ...).
/// La riga sotto "Notifiche in questo browser": cosa succede adesso e cosa fare.
String browserPushHint(BrowserPushStatus status) => switch (status) {
  BrowserPushStatus.on => 'Attive: arrivano anche con la pagina chiusa.',
  BrowserPushStatus.off =>
    'Spente: accendile per ricevere qui gli avvisi del club.',
  BrowserPushStatus.denied =>
    'Bloccate dal browser: consentile dal lucchetto accanto all\'indirizzo '
        'della pagina, poi torna qui.',
  BrowserPushStatus.needsInstall =>
    'Su iPhone e iPad: aggiungi l\'app alla schermata Home (Condividi, poi '
        '"Aggiungi alla schermata Home") e aprila da lì.',
  BrowserPushStatus.unavailable => 'Non ancora disponibili: riprova più tardi.',
  BrowserPushStatus.unsupported => 'Questo browser non le prevede.',
};

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text, {super.key, this.first = false});
  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(4, first ? 4 : 18, 4, 10),
    child: SectionLabel(text),
  );
}

/// Card con le voci di un gruppo, separate da un filo sottile.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(
    radius: 16,
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) Divider(height: 1, indent: 16, color: context.pal.divider),
          c,
        ],
      ],
    ),
  );
}

/// Voce di un gruppo: titolo, dettaglio a destra e freccetta.
class _Row extends StatelessWidget {
  const _Row({required this.title, this.onTap, this.detail, this.trailing});
  final String title;
  final VoidCallback? onTap;
  final String? detail;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(fontSize: 16, color: p.text),
                ),
              ),
              if (detail != null && detail!.isNotEmpty) ...[
                const SizedBox(width: 12),
                // Largo quanto serve: il resto della riga è del titolo, e la freccetta
                // resta sul bordo.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .4,
                  ),
                  child: Text(
                    detail!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 14, color: p.textMuted),
                  ),
                ),
              ],
              if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: p.textDisabled,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Notifiche spente su questo telefono, con il pulsante per riaccenderle: con la domanda del
/// sistema se non è mai stata fatta, altrimenti dalle impostazioni del telefono.
class _PhoneRemindersOff extends ConsumerWidget {
  const _PhoneRemindersOff({required this.canAsk});
  final bool canAsk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final phone = ref.read(phoneNotificationsProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.notifications_off_rounded, color: p.warning),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Promemoria spenti su questo telefono',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  canAsk
                      ? 'Attivali: ti avvisano di rispondere entro le 18:30 e di '
                            'entrare in party.'
                      : 'Le notifiche di MILANAC sono spente: accendile nelle '
                            'impostazioni del telefono.',
                  style: TextStyle(fontSize: 14, color: p.textSecondary),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: canAsk
                      ? () async => showAppMessage(await phone.turnOn())
                      : phone.openSettings,
                  child: Text(canAsk ? 'Attiva' : 'Apri impostazioni'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La foto in piccolo, nel cerchio con il bordo oro.
class _PhotoThumb extends StatelessWidget {
  const _PhotoThumb(this.member);
  final Member member;

  @override
  Widget build(BuildContext context) => Container(
    width: 30,
    height: 30,
    padding: const EdgeInsets.all(1.5),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: context.pal.chipBorder,
    ),
    // Fondo scuro fisso, come le foto dei membri nel resto dell'app.
    child: MemberAvatar(
      member: member,
      radius: 13.5,
      background: MilanacColors.surfaceHigh,
    ),
  );
}

/// Il profilo non è ancora arrivato (o non si carica): attesa o Riprova.
class _ProfileLoading extends StatelessWidget {
  const _ProfileLoading({required this.failed, required this.onRetry});
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 64,
    child: Center(
      child: failed
          ? TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Impossibile caricare il profilo. Riprova'),
            )
          : const SizedBox(width: 22, height: 22, child: GoldLoader(size: 22)),
    ),
  );
}

/// Dati personali: nome sulla carta, motto e i dati che vede solo il Direttivo.
class _PersonalDataPage extends ConsumerStatefulWidget {
  const _PersonalDataPage({required this.member});
  final Member member;

  @override
  ConsumerState<_PersonalDataPage> createState() => _PersonalDataPageState();
}

class _PersonalDataPageState extends ConsumerState<_PersonalDataPage> {
  late final _cardName = TextEditingController(text: widget.member.displayName);
  late final _motto = TextEditingController(text: widget.member.motto);
  late final _firstName = TextEditingController(text: widget.member.firstName);
  late final _lastName = TextEditingController(text: widget.member.lastName);
  late final _birthYear = TextEditingController(
    text: widget.member.birthYear?.toString(),
  );
  late final _gamertag = TextEditingController(text: widget.member.gamertag);
  late final _city = TextEditingController(text: widget.member.city);
  late String? _nationality = widget.member.nationality;
  late PreferredFoot? _foot = widget.member.preferredFoot;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _cardName,
      _motto,
      _firstName,
      _lastName,
      _birthYear,
      _gamertag,
      _city,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    final card = _text(_cardName);
    if (card == null || card.length < 2) {
      _toast('Scegli il nome da mettere sulla carta.');
      return;
    }
    if (card.length > 14) {
      _toast('Il nome sulla carta può avere al massimo 14 caratteri.');
      return;
    }
    final yearText = _text(_birthYear);
    final year = yearText == null ? null : int.tryParse(yearText);
    if (yearText != null &&
        (year == null || year < 1940 || year > DateTime.now().year - 8)) {
      _toast('Anno di nascita non valido.');
      return;
    }
    setState(() => _saving = true);
    // La versione più recente del membro (la foto potrebbe essere appena cambiata).
    final current =
        ref
            .read(rosaProvider)
            .value
            ?.where((m) => m.id == widget.member.id)
            .firstOrNull ??
        widget.member;
    try {
      await ref
          .read(rosaRepositoryProvider)
          .saveProfile(
            current.withPersonalData(
              displayName: card,
              gamertag: _text(_gamertag),
              birthDate: current.birthDate,
              city: _text(_city),
              nationality: _nationality,
              preferredFoot: _foot,
              firstName: _text(_firstName) ?? current.firstName,
              lastName: _text(_lastName) ?? current.lastName,
              birthYear: year ?? current.birthYear,
              motto: _text(_motto),
            ),
          );
      if (!mounted) return;
      _toast('Dati salvati.');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) _toast(friendlyError(e, action: 'Salvataggio non riuscito'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Scaffold(
      appBar: gateAppBar(title: 'DATI PERSONALI', divider: true),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
          children: [
            LabeledField(
              label: 'Nome sulla maglia e sulla carta',
              child: TextField(
                controller: _cardName,
                maxLength: 14,
                textCapitalization: TextCapitalization.characters,
              ),
            ),
            const SizedBox(height: 6),
            LabeledField(
              label: 'Il tuo motto',
              child: TextField(
                controller: _motto,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
              ),
            ),
            const SizedBox(height: 10),
            const SectionLabel('Anagrafica'),
            const SizedBox(height: 4),
            Text(
              'Nome, cognome e anno di nascita li vede solo il Direttivo.',
              style: TextStyle(color: p.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LabeledField(
                    label: 'Nome',
                    child: TextField(
                      controller: _firstName,
                      textCapitalization: TextCapitalization.words,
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
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LabeledField(
                    label: 'Anno di nascita',
                    child: TextField(
                      controller: _birthYear,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: LabeledField(
                    label: 'Gamertag / ID EA',
                    child: TextField(controller: _gamertag),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LabeledField(
              label: 'Città',
              child: TextField(
                controller: _city,
                textCapitalization: TextCapitalization.words,
              ),
            ),
            const SizedBox(height: 14),
            LabeledField(
              label: 'Nazionalità',
              child: DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue: nationalities.containsKey(_nationality)
                    ? _nationality
                    : null,
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Non indicata'),
                  ),
                  for (final MapEntry(:key, :value) in nationalities.entries)
                    DropdownMenuItem(
                      value: key,
                      child: Text('${flagEmoji(key)}  $value'),
                    ),
                ],
                onChanged: (v) => setState(() => _nationality = v),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Piede preferito',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in PreferredFoot.values)
                  ChoicePill(
                    label: f.label,
                    selected: _foot == f,
                    onTap: () => setState(() => _foot = _foot == f ? null : f),
                  ),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomActionBar(
        child: PrimaryButton(
          label: 'Salva i dati',
          fontSize: 16,
          busy: _saving,
          onPressed: _save,
        ),
      ),
    );
  }
}

/// "Esci dall'account": prima l'uscita (token delle notifiche, poi la sessione), con
/// l'attesa sul pulsante; quando la sessione si chiude è il router a portare al login.
/// La pagina non si chiude prima, così `ref` non si usa mai dopo che è sparita.
class LogoutTile extends ConsumerStatefulWidget {
  const LogoutTile({super.key});

  @override
  ConsumerState<LogoutTile> createState() => _LogoutTileState();
}

class _LogoutTileState extends ConsumerState<LogoutTile> {
  bool _busy = false;

  Future<void> _logout() async {
    setState(() => _busy = true);
    try {
      await logout(ref);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyError(e, action: 'Uscita non riuscita')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final radius = BorderRadius.circular(16);
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: p.border),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: _busy ? null : _logout,
        child: SizedBox(
          height: 52,
          child: Center(
            child: _busy
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: GoldLoader(size: 20, color: p.danger),
                  )
                : Text(
                    'Esci dall\'account',
                    style: TextStyle(
                      color: p.danger,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Nuova password (con quella attuale per la password del Direttivo): restituisce
/// (attuale, nuova).
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.title, this.askCurrent = false});
  final String title;
  final bool askCurrent;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _ok() {
    if (_next.text.length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('La nuova password deve avere almeno 8 caratteri.'),
        ),
      );
      return;
    }
    if (_next.text != _confirm.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Le due password non coincidono.')),
      );
      return;
    }
    Navigator.pop(context, (_current.text, _next.text));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.askCurrent) ...[
            TextField(
              controller: _current,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password attuale'),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _next,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Nuova password (almeno 8 caratteri)',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _confirm,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Ripeti la nuova password',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(onPressed: _ok, child: const Text('Cambia')),
    ],
  );
}

/// Password di iscrizione al club (quella che i nuovi scrivono per creare l'account):
/// restituisce la nuova password, oppure una stringa vuota per chiudere le iscrizioni.
class _SignupPasswordDialog extends StatefulWidget {
  const _SignupPasswordDialog({required this.alreadySet});

  /// C'è già una password: si può anche togliere (iscrizioni chiuse).
  final bool alreadySet;

  @override
  State<_SignupPasswordDialog> createState() => _SignupPasswordDialogState();
}

class _SignupPasswordDialogState extends State<_SignupPasswordDialog> {
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _hidden = true;

  @override
  void dispose() {
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _warn(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _ok() {
    if (_next.text.length < 8) {
      _warn('La password deve avere almeno 8 caratteri.');
      return;
    }
    if (_next.text.length > 72) {
      _warn('La password può avere al massimo 72 caratteri.');
      return;
    }
    if (_next.text != _confirm.text) {
      _warn('Le due password non coincidono.');
      return;
    }
    Navigator.pop(context, _next.text);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AlertDialog(
      title: const Text('Password di iscrizione'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Chi vuole creare un account (dall\'app o dal sito) deve scriverla. '
              'Dalla solo a chi entra nel club; se gira troppo, cambiala qui.',
              style: TextStyle(fontSize: 14, color: p.textSecondary),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _next,
              obscureText: _hidden,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Nuova password (almeno 8 caratteri)',
                suffixIcon: IconButton(
                  tooltip: _hidden ? 'Mostra' : 'Nascondi',
                  icon: Icon(
                    _hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () => setState(() => _hidden = !_hidden),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _confirm,
              obscureText: _hidden,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Ripetila'),
            ),
          ],
        ),
      ),
      actionsOverflowButtonSpacing: 4,
      actions: [
        if (widget.alreadySet)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            style: TextButton.styleFrom(foregroundColor: p.danger),
            child: const Text('Chiudi le iscrizioni'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annulla'),
        ),
        FilledButton(onPressed: _ok, child: const Text('Salva')),
      ],
    );
  }
}
