import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/appearance.dart';
import 'core/auth/providers.dart';
import 'core/config.dart';
import 'core/errors.dart';
import 'core/haptics.dart';
import 'core/push/browser_notifications.dart';
import 'core/push/device_tokens.dart';
import 'core/push/local_reminders.dart';
import 'core/push/push_service.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'features/chat/chat_alerts.dart';
import 'features/musica/soundtrack.dart';
import 'shared/rotation.dart';
import 'shared/wide_layout.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('it');
  if (!AppConfig.isDemo) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
      // Uscire un attimo (scegliere una foto, guardare un messaggio) non chiude il
      // collegamento: al ritorno non si riscarica tutto da capo. Pochi secondi: più a lungo
      // iPhone ferma l'app con il collegamento aperto, che al ritorno risulta caduto.
      realtimeLifecycleOptions: const RealtimeLifecycleOptions(
        disconnectAfterPause: Duration(seconds: 25),
      ),
    );
  }
  await PushService.instance.init();
  // Dati dal server: nuovi tentativi senza arrendersi quando la rete va e viene.
  runApp(const ProviderScope(retry: retryForever, child: MilanacApp()));
}

class MilanacApp extends ConsumerWidget {
  const MilanacApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    PushService.instance.onOpenRoute = router.go;

    // Notifiche del club solo per i membri approvati.
    ref.listen(profileProvider, (previous, next) {
      final profile = next.value;
      final tokens = ref.read(deviceTokensProvider);
      final browser = ref.read(browserNotificationsProvider.notifier);
      if (profile?.isApproved ?? false) {
        PushService.instance.subscribe(onToken: tokens.save);
        // Nel browser: una volta per ingresso, non a ogni aggiornamento del profilo.
        if (!(previous?.value?.isApproved ?? false)) browser.sync();
      } else if (next.hasValue && profile == null) {
        PushService.instance.unsubscribe(onRemoveToken: tokens.remove);
        browser.release();
      }
    });
    // Le notifiche del browser ascoltano da subito: un clic su una notifica apre la
    // sua sezione anche se l'app si sta ancora avviando.
    ref.listen(browserNotificationsProvider, (_, _) {});
    // Avvisi dei messaggi nuovi mentre l'app è aperta (dal tempo reale della chat).
    ref.listen(chatAlertsProvider, (_, _) {});
    // Promemoria programmati sul telefono: presenze da segnare e, per il Direttivo, i
    // risultati del lunedì e del mercoledì.
    ref.listen(localRemindersProvider, (_, _) {});

    // Musica di sottofondo: resta attiva per tutta la vita dell'app.
    ref.listen(soundtrackProvider, (_, _) {});
    // Vibrazioni accese o spente (scelta salvata sul telefono).
    ref.listen(vibrationsProvider, (_, _) {});

    return MaterialApp.router(
      title: 'MILANAC Pro Club',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(appearanceProvider).mode,
      routerConfig: router,
      scaffoldMessengerKey: messengerKey,
      // Su tutte le pagine: i telefoni restano in verticale, il testo del telefono si
      // ingrandisce fino al doppio (di più le pagine non ci starebbero) e sugli schermi
      // larghi gli avvisi in basso sono una striscia al centro.
      builder: (_, child) => PortraitOnPhones(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 2,
          child: WideSnackBars(child: child!),
        ),
      ),
      locale: const Locale('it'),
      supportedLocales: const [Locale('it'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}
