import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/features/novita/whats_new.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('assets/novita.json è della versione che si pubblica, e si legge in un '
      'attimo', () async {
    final news = parseWhatsNew(
      await rootBundle.loadString('assets/novita.json'),
    );
    final version = RegExp(
      r'^version: *(\S+)',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())![1]!;
    expect(
      version,
      startsWith('${news.version}.'),
      reason: 'versione nuova in pubspec.yaml: riscrivi le novità',
    );
    expect(news.rows.length, inInclusiveRange(3, 4));
    for (final r in news.rows) {
      expect(r.title.length, lessThanOrEqualTo(30), reason: r.title);
      expect(r.text.length, lessThanOrEqualTo(110), reason: r.text);
    }
  });
}
