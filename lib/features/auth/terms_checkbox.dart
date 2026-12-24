import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/providers.dart';
import '../../core/auth/terms.dart';
import '../../core/config.dart';
import '../../core/theme.dart';
import '../privacy/privacy_page.dart';

/// Chi ha creato l'account con l'email ha già accettato questi Termini (la versione viaggia
/// con l'account): in registrazione non si chiede due volte. Chi entra con Google e gli
/// altri li accetta lì.
final termsAcceptedProvider = Provider<bool>((ref) {
  if (AppConfig.isDemo) return false;
  return ref.watch(
    sessionProvider.select(
      (s) => s.value?.user.userMetadata?['terms_version'] == termsVersion,
    ),
  );
});

const termsMissingText =
    'Per iscriverti spunta la casella dei Termini d\'uso e della Privacy.';

/// La casella di chi si iscrive, con i due testi da aprire. [error]: si è provato ad andare
/// avanti senza spuntarla.
class TermsCheckbox extends StatelessWidget {
  const TermsCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.error = false,
  });
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: InkWell(
            key: const ValueKey('casella-termini'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => onChanged(!value),
            child: Row(
              children: [
                // Tutta la riga si tocca: la casella da sola è piccola.
                Checkbox(
                  value: value,
                  isError: error,
                  onChanged: (v) => onChanged(v ?? false),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Ho almeno $minimumAge anni, accetto i Termini d\'uso e ho '
                      'letto la Privacy.',
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.35,
                        color: error ? p.danger : p.text,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const LegalLinks(),
      ],
    );
  }
}

/// "Termini d'uso" e "Privacy", da leggere anche prima di avere un account.
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key});

  @override
  Widget build(BuildContext context) {
    Widget link(String label, Widget page) => TextButton(
      style: TextButton.styleFrom(
        foregroundColor: context.pal.textSecondary,
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(
          fontFamily: bodyFont,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          decoration: TextDecoration.underline,
        ),
      ),
      onPressed: () =>
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => page)),
      child: Text(label),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        link('Termini d\'uso', const TermsPage()),
        link('Privacy', const PrivacyPage()),
      ],
    );
  }
}
