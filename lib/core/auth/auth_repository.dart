import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../errors.dart';
import 'terms.dart';

/// Metodi di accesso social che la schermata di login può offrire.
enum LoginMethod { google, microsoft, yahoo, apple }

/// Quelli accesi su Supabase, dalla risposta di `/auth/v1/settings`: un pulsante che porta a
/// "provider is not enabled" è peggio di nessun pulsante, e i negozi rifiutano l'app. Yahoo è
/// un provider personalizzato e lì non compare: lo dice [yahoo].
Set<LoginMethod> loginMethodsOf(Object? settings, {bool yahoo = false}) {
  final external = settings is Map ? settings['external'] : null;
  bool on(String provider) => external is Map && external[provider] == true;
  return {
    if (on('google')) LoginMethod.google,
    if (on('azure')) LoginMethod.microsoft,
    if (yahoo) LoginMethod.yahoo,
    if (on('apple')) LoginMethod.apple,
  };
}

/// Esito della registrazione con email: con la conferma dell'email attiva,
/// la sessione parte solo dopo aver aperto il link ricevuto.
enum EmailSignUpResult { needsConfirmation, signedIn, alreadyRegistered }

/// Con la conferma dell'email attiva, Supabase risponde a un'email già registrata come a
/// una nuova (per non rivelare chi è iscritto) ma senza identità e senza inviare nulla.
EmailSignUpResult signUpResultOf(AuthResponse res) {
  if (res.session != null) return EmailSignUpResult.signedIn;
  final identities = res.user?.identities;
  if (identities != null && identities.isEmpty) {
    return EmailSignUpResult.alreadyRegistered;
  }
  return EmailSignUpResult.needsConfirmation;
}

/// iOS risponde "errore sconosciuto" soprattutto quando sull'iPhone non c'è un account Apple.
const appleFailedText =
    'Accesso con Apple non riuscito: controlla nelle Impostazioni dell\'iPhone di essere entrato '
    'con il tuo account Apple.';

const alreadyRegisteredText =
    'Esiste già un account con questa email: prova ad accedere o recupera la password.';

/// Indirizzo della web app senza quello che segue "#" e senza parametri (es.
/// `https://milanacproclub.vercel.app/app/`): va tra i Redirect URLs di Supabase.
String webAppUrl(Uri base) => Uri(
  scheme: base.scheme,
  host: base.host,
  port: base.hasPort ? base.port : null,
  path: base.path.isEmpty ? '/' : base.path,
).toString();

abstract class AuthRepository {
  /// Nome e cognome dati da Apple, che li dice solo al primo accesso: la registrazione li fa
  /// trovare già scritti (Apple non vuole che l'app li richieda).
  ({String first, String last})? appleName;

  /// Gli accessi social che funzionano adesso.
  Future<Set<LoginMethod>> loginMethods();
  Future<void> signIn(LoginMethod method);
  Future<void> signInWithEmail(String email, String password);
  Future<EmailSignUpResult> signUpWithEmail(String email, String password);
  Future<void> resendConfirmation(String email);
  Future<void> sendPasswordReset(String email);
  Future<void> updatePassword(String newPassword);
  Future<void> signOut();

  /// Elimina definitivamente l'account (funzione `delete_my_account` nel database).
  Future<void> deleteAccount();

  /// false se quell'account non c'è più (`account_exists`, migrazione 0052). Lo può
  /// chiedere anche chi non è entrato.
  Future<bool> accountExists(String userId);
}

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client);

  final SupabaseClient _client;

  @override
  ({String first, String last})? appleName;

  /// Dove riportano i link delle email (conferma, password dimenticata) e i login
  /// social: sul telefono all'app, nel browser alla pagina da cui la web app è aperta.
  String? get _redirect =>
      kIsWeb ? webAppUrl(Uri.base) : AppConfig.authRedirect;

  @override
  Future<Set<LoginMethod>> loginMethods() async {
    final res = await http
        .get(
          Uri.parse('${AppConfig.supabaseUrl}/auth/v1/settings'),
          headers: {'apikey': AppConfig.supabaseAnonKey},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw http.ClientException('Accessi: ${res.statusCode}');
    }
    return loginMethodsOf(jsonDecode(res.body), yahoo: AppConfig.yahooLogin);
  }

  @override
  Future<void> signIn(LoginMethod method) async {
    switch (method) {
      case LoginMethod.google:
        await _client.auth.signInWithOAuth(
          OAuthProvider.google,
          redirectTo: _redirect,
        );
      case LoginMethod.microsoft:
        // Account personali Microsoft (Hotmail/Outlook/Live) tramite provider Azure, tenant "common".
        await _client.auth.signInWithOAuth(
          OAuthProvider.azure,
          redirectTo: _redirect,
          scopes: 'email openid profile',
        );
      case LoginMethod.apple:
        await _signInWithApple();
      case LoginMethod.yahoo:
        // Provider OIDC personalizzato configurato in Supabase con identificativo "custom:yahoo".
        await _client.auth.signInWithOAuth(
          const OAuthProvider('custom:yahoo'),
          redirectTo: _redirect,
          scopes: 'openid email profile',
        );
    }
  }

  /// Con il pannello dell'iPhone, senza browser: su Supabase basta il nome del pacchetto
  /// (docs/SETUP_SUPABASE.md, punto 6), senza la chiave da rifare ogni 6 mesi.
  Future<void> _signInWithApple() async {
    final nonce = _client.auth.generateRawNonce();
    final AuthorizationCredentialAppleID apple;
    try {
      apple = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: sha256.convert(utf8.encode(nonce)).toString(),
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      // Pannello chiuso: chi ha cambiato idea non ha bisogno di un avviso.
      if (e.code == AuthorizationErrorCode.canceled) return;
      throw const AuthException(appleFailedText);
    }
    final token = apple.identityToken;
    if (token == null) throw const AuthException(appleFailedText);
    final (first, last) = (apple.givenName ?? '', apple.familyName ?? '');
    // Prima di entrare: la pagina di registrazione si apre appena c'è la sessione.
    if ('$first$last'.isNotEmpty) appleName = (first: first, last: last);
    await _client.auth.signInWithIdToken(
      provider: OAuthProvider.apple,
      idToken: token,
      nonce: nonce,
    );
  }

  @override
  Future<void> signInWithEmail(String email, String password) =>
      _client.auth.signInWithPassword(email: email.trim(), password: password);

  @override
  Future<EmailSignUpResult> signUpWithEmail(
    String email,
    String password,
  ) async {
    final res = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: _redirect,
      // Il modulo parte solo con la casella dei Termini spuntata.
      data: {'terms_version': termsVersion},
    );
    return signUpResultOf(res);
  }

  @override
  Future<void> resendConfirmation(String email) => _client.auth.resend(
    type: OtpType.signup,
    email: email.trim(),
    emailRedirectTo: _redirect,
  );

  @override
  Future<void> sendPasswordReset(String email) =>
      _client.auth.resetPasswordForEmail(email.trim(), redirectTo: _redirect);

  @override
  Future<void> updatePassword(String newPassword) =>
      _client.auth.updateUser(UserAttributes(password: newPassword));

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } on AuthException {
      // La sessione sul telefono si chiude prima di avvisare il server: se poi manca la
      // rete il token scade da solo e per l'utente l'uscita è comunque riuscita.
      if (_client.auth.currentSession != null) rethrow;
    }
  }

  @override
  Future<void> deleteAccount() async {
    await _client.rpc('delete_my_account');
    await _client.auth.signOut();
  }

  @override
  Future<bool> accountExists(String userId) async =>
      await _client.rpc('account_exists', params: {'p_account': userId})
          as bool;
}

/// In demo (e nei test) non c'è nessun server: ogni azione è un finto successo.
class DemoAuthRepository implements AuthRepository {
  @override
  ({String first, String last})? appleName;
  @override
  Future<Set<LoginMethod>> loginMethods() async => LoginMethod.values.toSet();
  @override
  Future<void> signIn(LoginMethod method) async {}
  @override
  Future<void> signInWithEmail(String email, String password) async {}
  @override
  Future<EmailSignUpResult> signUpWithEmail(
    String email,
    String password,
  ) async => EmailSignUpResult.needsConfirmation;
  @override
  Future<void> resendConfirmation(String email) async {}
  @override
  Future<void> sendPasswordReset(String email) async {}
  @override
  Future<void> updatePassword(String newPassword) async {}
  @override
  Future<void> signOut() async {}
  @override
  Future<void> deleteAccount() async {}
  @override
  Future<bool> accountExists(String userId) async => true;
}

/// Messaggio comprensibile per gli errori di accesso più comuni.
String friendlyAuthError(Object e) {
  final msg = e is AuthException ? e.message : e.toString();
  final m = msg.toLowerCase();
  if (m.contains('invalid login credentials')) {
    return 'Email o password non corretti.';
  }
  if (m.contains('email not confirmed')) {
    return 'Conferma prima la tua email: apri il link che ti abbiamo inviato.';
  }
  if (m.contains('already registered') ||
      m.contains('already been registered')) {
    return alreadyRegisteredText;
  }
  // La creazione dell'account è stata fermata dal database: manca il via libera della
  // password del club (scaduto dopo 30 minuti, o app non aggiornata).
  if (m.contains('database error saving new user')) {
    return 'Per creare un account serve la password del club: riscrivila e riprova.';
  }
  // Il server di posta di prova di Supabase scrive solo a chi fa parte del progetto, e poche
  // volte l'ora (docs/SETUP_SUPABASE.md, punto 7).
  if (m.contains('not authorized') || m.contains('error sending')) {
    return 'L\'email non è partita: entra con Google o avvisa il Direttivo.';
  }
  if (m.contains('password should be')) {
    return 'La password è troppo corta.';
  }
  if (m.contains('rate limit') || m.contains('too many')) {
    return 'Troppi tentativi: riprova tra qualche minuto.';
  }
  if (m.contains('invalid email') || m.contains('unable to validate email')) {
    return 'Indirizzo email non valido.';
  }
  if (m.contains('socket') ||
      m.contains('network') ||
      m.contains('failed host')) {
    return 'Nessuna connessione: controlla la rete e riprova.';
  }
  return friendlyError(e);
}

/// Testo per un errore arrivato con un link (email di conferma, password dimenticata,
/// ritorno dal login social). null per quelli da non mostrare: la rete durante il rinnovo
/// della sessione (l'app riprova da sola) e la sessione persa all'avvio (si torna al login).
String? authLinkErrorText(Object e) {
  if (e is! AuthException ||
      e is AuthRetryableFetchException ||
      e is AuthSessionMissingException ||
      e.code == 'session_expired' ||
      e.code == 'session_missing') {
    return null;
  }
  // Errori scritti nel link: error_code finisce in statusCode, error in code
  // (es. otp_expired, access_denied).
  final codes = {e.code, e.statusCode};
  final m = e.message.toLowerCase();
  if (codes.contains('otp_expired') ||
      codes.contains('flow_state_not_found') ||
      codes.contains('flow_state_expired') ||
      codes.contains('bad_code_verifier') ||
      m.contains('email link') ||
      m.contains('code verifier')) {
    return 'Il link dell\'email non è più valido (scaduto o già usato): '
        'chiedine uno nuovo.';
  }
  return 'Accesso non riuscito: riprova.';
}
