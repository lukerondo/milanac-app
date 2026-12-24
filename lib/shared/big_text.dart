import 'package:flutter/material.dart';

/// Per i comandi che coprono o stringono la pagina (le barre della lavagna, i pulsanti che
/// galleggiano): qui il testo grande del telefono si ferma a 1,3. Il resto dell'app arriva
/// al doppio.
class LimitedText extends StatelessWidget {
  const LimitedText({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child);
}

/// Campi corti di un foglio, uno accanto all'altro. Con il testo grande vanno uno sotto
/// l'altro: affiancati, i loro nomi si taglierebbero.
class FieldRow extends StatelessWidget {
  const FieldRow({super.key, required this.fields, this.flex});
  final List<Widget> fields;

  /// Quanto spazio prende ogni campo in riga (null = tutti uguali).
  final List<int>? flex;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) > 13
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: fields,
        )
      : Row(
          spacing: 12,
          children: [
            for (final (i, field) in fields.indexed)
              Expanded(flex: flex?[i] ?? 1, child: field),
          ],
        );
}
