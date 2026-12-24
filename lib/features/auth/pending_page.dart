import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/theme.dart';
import '../../shared/ui.dart';
import '../carta/fut_card.dart';
import '../carta/live_card.dart';
import '../rosa/member.dart';
import '../walkout/celebrations.dart';
import 'delete_account.dart';
import 'entry_alerts.dart';
import 'entry_request.dart';
import 'gate_ui.dart';

/// Fuori dal club finché il Direttivo non decide:
/// - richiesta d'ingresso fatta (regolamento accettato): si aspetta che un membro del
///   Direttivo la accetti da Rosa e squadre;
/// - richiesta rifiutata: l'account non c'è più, si può solo uscire;
/// - account rimosso o sospeso: si aspetta che venga riattivato (Rosa e squadre →
///   Rimossi → Riattiva).
/// Il profilo è ascoltato in tempo reale, quindi la pagina si sblocca da sola.
class PendingPage extends ConsumerStatefulWidget {
  const PendingPage({super.key});

  @override
  ConsumerState<PendingPage> createState() => _PendingPageState();
}

class _PendingPageState extends ConsumerState<PendingPage> {
  /// Ogni quanto si chiede al server se la richiesta è stata rifiutata: di un profilo
  /// cancellato il tempo reale non avvisa.
  static const _recheck = Duration(minutes: 2);
  late final Timer _timer;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      _recheck,
      (_) => ref.invalidate(entryRefusedProvider),
    );
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(entryRefusedProvider);
        // Le notifiche si accendono e si spengono anche dalle impostazioni del telefono.
        ref.invalidate(entryReminderProvider);
      },
    );
    ref.listenManual(profileProvider, (before, now) {
      // Uscendo, il profilo si ricarica tenendo per un attimo quello di prima: la richiesta
      // appena chiusa non va segnata di nuovo.
      if (!now.isLoading) _onProfile(before?.value, now.value);
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _timer.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _onProfile(Profile? before, Profile? now) {
    if (now?.awaitingApproval ?? false) {
      ref.read(entryRequestProvider).remember(now!.id);
    }
    // Accettato mentre aspettava: la Home si apre sotto la copertura e parte il walkout con
    // la sua carta, come per chi entra accettando il regolamento.
    if (before != null &&
        before.role == ClubRole.pending &&
        (now?.isApproved ?? false)) {
      ref.read(entranceProvider.notifier).begin();
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider).value;
    if (ref.watch(entryRefusedProvider).value ?? false) {
      return const GateScaffold(body: SafeArea(child: EntryRefused()));
    }
    final waiting = profile != null && profile.awaitingApproval;
    final body = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (waiting) ..._waiting() else ..._blocked(profile),
              const SizedBox(height: 20),
              const LeaveButton(),
              const SizedBox(height: 4),
              const DeleteAccountButton(),
            ],
          ),
        ),
      ),
    );
    return GateScaffold(
      body: waiting
          ? SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _CardCover(profile),
                  SafeArea(top: false, child: body),
                ],
              ),
            )
          : SafeArea(
              child: Center(child: SingleChildScrollView(child: body)),
            ),
    );
  }

  List<Widget> _waiting() {
    final p = context.pal;
    return [
      _Notice(
        color: p.accentTint,
        border: p.accentTintBorder,
        children: [
          const _Step('Profilo fatto'),
          const _Step('Regolamento accettato'),
          const _Step('Il Direttivo ti accetta', done: false),
          const SizedBox(height: 10),
          Text(
            'Richiesta inviata. Appena un membro del Direttivo la accetta questa pagina '
            'si sblocca da sola e parte la tua carta.',
            style: TextStyle(color: p.text, fontSize: 15, height: 1.4),
          ),
        ],
      ),
      const SizedBox(height: 14),
      const EntryAlert(),
      const SizedBox(height: 10),
      Text(
        'Se ci mette troppo, scrivi a qualcuno del Direttivo.',
        textAlign: TextAlign.center,
        style: TextStyle(color: p.textMuted, fontSize: 14),
      ),
    ];
  }

  List<Widget> _blocked(Profile? profile) {
    final p = context.pal;
    return [
      Center(child: Image.asset('assets/images/stemma_256.png', height: 96)),
      const SizedBox(height: 20),
      Center(
        child: GateTitle(
          profile == null
              ? 'Account non attivo'
              : 'Ciao ${profile.displayName}',
          size: 24,
          gold: true,
        ),
      ),
      const SizedBox(height: 16),
      _Notice(
        color: p.dangerBg,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.block_rounded, color: p.danger),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Il tuo account è stato rimosso o sospeso dal Direttivo. Chiedi a un '
                  'membro del Direttivo di riattivarlo da Rosa e squadre: appena lo fa, '
                  'questa pagina si sblocca da sola.',
                  style: TextStyle(color: p.text, fontSize: 15, height: 1.4),
                ),
              ),
            ],
          ),
        ],
      ),
    ];
  }
}

/// La carta di chi aspetta, com'è uscita dalla registrazione, già davanti allo stadio: manca
/// solo l'ultimo passo.
class _CardCover extends StatelessWidget {
  const _CardCover(this.me);
  final Profile me;

  @override
  Widget build(BuildContext context) {
    final low = MediaQuery.sizeOf(context).height < 700;
    return StadiumCover(
      padding: EdgeInsets.fromLTRB(24, low ? 12 : 20, 24, low ? 26 : 38),
      fadeFrom: .9,
      child: Column(
        children: [
          SizedBox(
            width: low ? 116 : 150,
            child: LiveCard(
              child: FutCard(
                member: Member(
                  id: me.id,
                  displayName: me.displayName,
                  role: me.role,
                  joinedAt: DateTime(2026),
                  teams: me.teams,
                  overall: me.overall,
                  fieldPosition: me.fieldPosition,
                  shirtNumber: me.shirtNumber,
                  platform: GamePlatform.values.asNameMap()[me.platform],
                  avatarPath: me.avatarPath,
                ),
              ),
            ),
          ),
          SizedBox(height: low ? 8 : 12),
          Text(
            'CIAO ${me.displayName.toUpperCase()}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: sportFont,
              fontWeight: FontWeight.w600,
              fontSize: 24,
              letterSpacing: 1,
              color: HeroText.accent,
              shadows: coverShadows,
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.color, this.border, required this.children});
  final Color color;
  final Color? border;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(16),
      border: border == null ? null : Border.all(color: border!),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

/// Un passo per entrare: fatto (spunta) o da aspettare (clessidra).
class _Step extends StatelessWidget {
  const _Step(this.text, {this.done = true});
  final String text;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle_rounded : Icons.hourglass_top_rounded,
            size: 20,
            color: p.accentText,
            semanticLabel: done ? 'Fatto' : 'In attesa',
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 15,
                fontWeight: done ? FontWeight.w500 : FontWeight.w700,
                color: p.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
