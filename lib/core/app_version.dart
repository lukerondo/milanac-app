import 'dart:convert';

import 'package:flutter/services.dart' show appBuildName, appBuildNumber;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'clock.dart';

/// "1.1.0 (263581412)": versione e numero della build (tools/numero_build.sh), gli stessi di
/// Google Play e TestFlight. Nelle build di sviluppo e nei test non c'è.
final appVersionProvider = Provider<String?>(
  (ref) => appBuildName == null
      ? null
      : '$appBuildName${appBuildNumber == null ? '' : ' ($appBuildNumber)'}',
);

/// Una versione più nuova dell'APK di prova.
typedef AppUpdate = ({String version, int build});

/// Dove si scarica l'APK di prova: sempre la stessa pagina, il file cambia a ogni versione.
final testApkUrl = Uri.parse('$_release/MILANAC.apk');
const _release =
    'https://github.com/lukerondo/milanac-app/releases/download/apk-di-prova';

/// L'app è l'APK scaricato dal link (lo accende solo la compilazione degli APK di prova). Le
/// app dei negozi e di TestFlight si aggiornano da sole, e Google Play vieta altre strade.
const _isTestApk = bool.fromEnvironment('APK_DI_PROVA');

/// Il numero di questa build, se è un APK di prova. A parte per i test.
final testApkBuildProvider = Provider<int?>(
  (ref) => _isTestApk ? int.tryParse(appBuildNumber ?? '') : null,
);

/// Legge `versione.json` accanto all'APK: `{"versione": "1.1.0", "build": 263581412}`.
final latestTestApkProvider = Provider<Future<String> Function()>(
  (ref) => () async {
    final r = await http
        .get(Uri.parse('$_release/versione.json'))
        .timeout(const Duration(seconds: 15));
    return r.statusCode == 200 ? utf8.decode(r.bodyBytes) : '';
  },
);

/// La versione nuova da scaricare; null se questa è l'ultima o se non si riesce a sapere. Si
/// ricontrolla al ritorno in primo piano, al massimo ogni sei ore.
final appUpdateProvider = FutureProvider<AppUpdate?>((ref) async {
  final mine = ref.watch(testApkBuildProvider);
  if (mine == null) return null;
  // L'orologio e non un cronometro: su Android quello si ferma quando il telefono dorme.
  final now = ref.read(clockProvider);
  final checked = now();
  final lifecycle = AppLifecycleListener(
    onResume: () {
      if (now().difference(checked).inHours.abs() >= 6) ref.invalidateSelf();
    },
  );
  ref.onDispose(lifecycle.dispose);
  try {
    final data = jsonDecode(await ref.watch(latestTestApkProvider)());
    if (data case {'versione': final String version, 'build': final int build}
        when build > mine) {
      return (version: version, build: build);
    }
  } catch (_) {
    // Senza rete o con una risposta strana: si riprova la prossima volta.
  }
  return null;
});
