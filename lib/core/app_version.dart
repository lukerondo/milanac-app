import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appBuildName, appBuildNumber;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'auth/providers.dart';
import 'clock.dart';
import 'config.dart';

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
  _recheckOnResume(ref);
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

/// Rifà il controllo quando si torna nell'app: dopo sei ore, o subito se [soon]. Conta
/// l'orologio e non un cronometro, che su Android si ferma quando il telefono dorme.
void _recheckOnResume(Ref ref, {bool Function()? soon}) {
  final now = ref.read(clockProvider);
  final checked = now();
  final lifecycle = AppLifecycleListener(
    onResume: () {
      if ((soon?.call() ?? false) ||
          now().difference(checked).inHours.abs() >= 6) {
        ref.invalidateSelf();
      }
    },
  );
  ref.onDispose(lifecycle.dispose);
}

/// Il telefono nella funzione `app_minimum_build` (migrazione 0050); null dove non c'è un
/// minimo: nel browser l'app è sempre l'ultima, e il Mac non passa da un negozio.
String? get _platform => kIsWeb
    ? null
    : switch (defaultTargetPlatform) {
        TargetPlatform.android => 'android',
        TargetPlatform.iOS => 'ios',
        _ => null,
      };

/// Il numero di questa build, se è una di quelle pubblicate per i telefoni. Le build di sviluppo
/// hanno 1 e non si fermano mai.
final publishedBuildProvider = Provider<int?>((ref) {
  final number = appBuildNumber ?? '';
  return kReleaseMode &&
          !AppConfig.isDemo &&
          _platform != null &&
          isPublishedBuild(number)
      ? int.tryParse(number)
      : null;
});

/// Un numero di tools/numero_build.sh: anno, giorno dell'anno, ore e minuti, 9 cifre. Le stesse
/// che accetta `app_minimum_build`.
@visibleForTesting
bool isPublishedBuild(String number) => RegExp(r'^\d{9}$').hasMatch(number);

/// Il numero di build più vecchio che il club lascia entrare; null se non c'è un minimo.
final minimumBuildProvider = Provider<Future<int?> Function()>(
  (ref) => () async {
    final value = await ref
        .read(supabaseProvider)
        .rpc<dynamic>('app_minimum_build', params: {'p_platform': _platform})
        .timeout(const Duration(seconds: 15));
    return value as int?;
  },
);

/// Questa versione è troppo vecchia: si vede solo "Aggiorna l'app" (`UpdatePage`). Se il
/// server non risponde si entra lo stesso. Si ricontrolla tornando nell'app: ogni sei ore se
/// andava bene, subito se era ferma o se non si era riusciti a sapere.
final updateRequiredProvider = FutureProvider<bool>((ref) async {
  final mine = ref.watch(publishedBuildProvider);
  if (mine == null) return false;
  var fine = false;
  _recheckOnResume(ref, soon: () => !fine);
  try {
    final minimum = await ref.watch(minimumBuildProvider)();
    fine = minimum == null || mine >= minimum;
    return !fine;
  } catch (_) {
    return false;
  }
});

/// L'app nell'App Store, quando c'è (`APP_STORE_ID` in `env/prod.json`: il numero nel
/// link della sua pagina). Senza, su iPhone si arriva da TestFlight.
const _appStoreId = String.fromEnvironment('APP_STORE_ID');

/// Dove si prende la versione nuova: da dove si era presa questa.
typedef UpdateSource = ({String button, Uri url, String help});

final updateSourceProvider = Provider<UpdateSource>((ref) {
  if (_isTestApk) {
    return (
      button: 'Scarica la versione nuova',
      url: testApkUrl,
      help: 'Quando è scaricata aprila: si installa sopra questa.',
    );
  }
  if (defaultTargetPlatform != TargetPlatform.iOS) {
    return (
      button: 'Apri il Play Store',
      url: Uri.parse(
        'https://play.google.com/store/apps/details?id=com.milanacproclub.milanac',
      ),
      help: 'Nella pagina di MILANAC tocca «Aggiorna».',
    );
  }
  return _appStoreId.isEmpty
      ? (
          button: 'Apri TestFlight',
          url: Uri.parse('itms-beta://'),
          help: 'In TestFlight tocca «Aggiorna» accanto a MILANAC.',
        )
      : (
          button: 'Apri l\'App Store',
          url: Uri.parse('https://apps.apple.com/app/id$_appStoreId'),
          help: 'Nella pagina di MILANAC tocca «Aggiorna».',
        );
});
