import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/auth/profile.dart';
import '../../core/errors.dart';
import '../../core/teams.dart';
import '../../core/theme.dart';
import '../../shared/ui.dart';
import '../auth/gate_ui.dart' show ChoicePill, GateTitle;
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';

/// Che cosa potrà fare chi entra nel Direttivo: si legge nella richiesta e prima di
/// accettarla.
const direttivoPowers =
    'vedere i dati di tutti, cambiare squadre e ruoli, sospendere i membri e cancellare '
    'gli account';

/// Chi chiede di entrare, per il Direttivo: nome vero, squadre e ruolo in campo.
String joinRequestDetail(Member m) => [
  if (m.fullName != m.displayName) m.fullName,
  m.teams.map((t) => t.label).join(' e '),
  ?m.fieldPosition,
  if (m.requestedRole == ClubRole.direttivo) 'chiede il Direttivo',
].join(' · ');

/// Come entra chi viene accettato: con il ruolo che ha chiesto, o come giocatore di una
/// squadra ([asPlayer]) anche se aveva chiesto il Direttivo.
typedef _Entry = ({Team? asPlayer});

/// Accetta nel club chi ha chiesto di entrare, dopo una conferma con i suoi dati.
Future<void> acceptEntryRequest(
  BuildContext context,
  WidgetRef ref,
  Member m,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final rosa = ref.read(rosaRepositoryProvider);
  final entry = m.requestedRole == ClubRole.direttivo
      ? await showModalBottomSheet<_Entry>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => _DirettivoRequestSheet(m),
        )
      : await showDialog<_Entry>(
          context: context,
          builder: (_) => _PlayerRequestDialog(m),
        );
  if (entry == null) return;
  try {
    switch (entry.asPlayer) {
      case final team?:
        await rosa.approveAsPlayer(m.id, team);
      case null:
        await rosa.approve(m.id);
    }
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(friendlyError(e, action: 'Non accettato'))),
    );
    return;
  }
  messenger
    // Accettandone più di uno conta l'ultimo: il messaggio di prima non fa aspettare.
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('${m.displayName} è entrato nel club.'),
        duration: const Duration(seconds: 10),
        persist: false,
        // Ad app chiusa non è detto che gli suoni il telefono: glielo si scrive.
        action: SnackBarAction(
          label: 'Avvisalo',
          onPressed: () => _tellThem(messenger, m),
        ),
      ),
    );
}

/// Il messaggio da mandare (WhatsApp o dove si vuole) a chi è stato accettato.
@visibleForTesting
String welcomeShareText(Member m) =>
    'Ciao ${m.firstName ?? m.displayName}, sei nel club! Apri l\'app: ti aspetta la tua '
    'carta.';

Future<void> _tellThem(ScaffoldMessengerState messenger, Member m) async {
  try {
    await SharePlus.instance.share(ShareParams(text: welcomeShareText(m)));
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(friendlyError(e, action: 'Condivisione non riuscita')),
      ),
    );
  }
}

/// Un giocatore: sì o no.
class _PlayerRequestDialog extends StatelessWidget {
  const _PlayerRequestDialog(this.member);
  final Member member;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Accettare ${member.displayName}?'),
    content: Text(
      '${joinRequestDetail(member)}\n\nEntra nel club e vede tutta l\'app. '
      'Se non lo conosci, rifiuta: il suo account viene eliminato.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop<_Entry>(context, (asPlayer: null)),
        child: const Text('Accetta'),
      ),
    ],
  );
}

/// Chi ha chiesto il Direttivo: le due strade, ognuna con che cosa comporta.
class _DirettivoRequestSheet extends StatefulWidget {
  const _DirettivoRequestSheet(this.member);
  final Member member;

  @override
  State<_DirettivoRequestSheet> createState() => _DirettivoRequestSheetState();
}

class _DirettivoRequestSheetState extends State<_DirettivoRequestSheet> {
  /// La squadra se entra come giocatore: una sola, la prima che ha scelto.
  late Team _team = Team.values.firstWhere(
    widget.member.teams.contains,
    orElse: () => Team.milanac,
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final m = widget.member;
    final roles = m.direttivoLabel;
    final text = TextStyle(fontSize: 15, height: 1.35, color: p.textSecondary);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GateTitle('Accettare ${m.displayName}?', size: 20),
            const SizedBox(height: 4),
            Text(joinRequestDetail(m), style: text),
            const SizedBox(height: 14),
            AppCard(
              color: p.surfaceHigh,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const GateTitle('Nel Direttivo', size: 16),
                  const SizedBox(height: 4),
                  Text(
                    '${roles.isEmpty ? '' : '$roles. '}Potrà $direttivoPowers.',
                    style: text,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () =>
                        Navigator.pop<_Entry>(context, (asPlayer: null)),
                    child: const Text('Accetta nel Direttivo'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            AppCard(
              color: p.surfaceHigh,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const GateTitle('Come giocatore', size: 16),
                  const SizedBox(height: 4),
                  Text(
                    'Usa l\'app come tutti. Nel Direttivo lo metti anche dopo, da qui.',
                    style: text,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in Team.values)
                        ChoicePill(
                          label: t.label,
                          selected: _team == t,
                          onTap: () => setState(() => _team = t),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () =>
                        Navigator.pop<_Entry>(context, (asPlayer: _team)),
                    child: const Text('Accetta come giocatore'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
