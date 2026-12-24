import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../shared/scene.dart';
import '../../shared/scene_sheet.dart';
import '../../shared/ui.dart';

/// Le novità dell'ultima versione, da `assets/novita.json`. Si riscrivono a ogni versione
/// nuova: `test/novita_test.dart` avvisa se sono rimaste quelle di prima.
typedef WhatsNew = ({
  String version,
  String title,
  List<({IconData icon, String title, String text})> rows,
});

/// Le icone che si possono usare nel file.
const _icons = {
  'stadio': Icons.stadium_rounded,
  'presenze': Icons.how_to_reg_rounded,
  'classifica': Icons.leaderboard_rounded,
  'chat': Icons.forum_rounded,
  'formazione': Icons.groups_rounded,
  'pausa': Icons.pause_circle_rounded,
};

WhatsNew parseWhatsNew(String json) {
  final data = jsonDecode(json) as Map<String, dynamic>;
  return (
    version: data['versione'] as String,
    title: data['titolo'] as String,
    rows: [
      for (final r in (data['righe'] as List).cast<Map<String, dynamic>>())
        (
          icon: _icons[r['icona']]!,
          title: r['titolo'] as String,
          text: r['testo'] as String,
        ),
    ],
  );
}

final whatsNewProvider = FutureProvider<WhatsNew>(
  (ref) async =>
      parseWhatsNew(await rootBundle.loadString('assets/novita.json')),
);

/// Il foglio con le novità: poche righe e "Ho capito".
Future<void> showWhatsNew(BuildContext context, WhatsNew news) =>
    showSceneSheet<void>(
      context,
      builder: (context) {
        final p = context.pal;
        return SceneSheet(
          scene: Scene.stadio,
          title: news.title,
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Ho capito'),
            ),
          ],
          children: [
            for (final r in news.rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: MergeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconTile(r.icon, size: 44),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.title,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: p.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              r.text,
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.35,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
