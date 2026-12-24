import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../shared/app_shell.dart';
import '../../shared/gold_loader.dart';
import '../auth/gate_ui.dart';
import '../regolamento/regolamento_page.dart';

/// Contatto dei due testi: l'email del club (`CONTACT_EMAIL`) o, se non è stata
/// impostata, il Direttivo in chat (mai un indirizzo inventato).
String privacyContact([String email = AppConfig.contactEmail]) =>
    email.trim().isEmpty ? 'scrivi al Direttivo nella chat del club.' : email;

/// Informativa sulla privacy (stesso testo da pubblicare per gli store).
class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const _LegalPage(title: 'PRIVACY', file: 'privacy');
}

/// Termini d'uso, da accettare per iscriversi (stesso testo della pagina del sito).
class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const _LegalPage(title: 'TERMINI D\'USO', file: 'termini');
}

class _LegalPage extends StatelessWidget {
  const _LegalPage({required this.title, required this.file});
  final String title;

  /// Nome del testo in `assets/legal/`.
  final String file;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: gateAppBar(
        title: title,
        divider: true,
        // Aperta dal suo indirizzo non c'è niente sotto: indietro porta nell'app.
        leading: Navigator.canPop(context)
            ? null
            : BackArrow(
                tooltip: 'Vai all\'app',
                onPressed: () => context.go('/'),
              ),
      ),
      body: ContentWidth(
        child: FutureBuilder<String>(
          future: rootBundle.loadString('assets/legal/$file.md'),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Center(child: GoldLoader());
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              child: SimpleRichText(
                snap.data!.replaceAll('{{EMAIL}}', privacyContact()),
              ),
            );
          },
        ),
      ),
    );
  }
}
