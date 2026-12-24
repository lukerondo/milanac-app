import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/profile.dart';
import '../../core/auth/providers.dart';
import '../../core/auth/signup_gate.dart';
import '../../core/auth/terms.dart';
import '../../core/config.dart';
import '../../core/errors.dart';
import '../../core/teams.dart';
import '../rosa/member.dart';

/// I dati raccolti nei tre passi della registrazione (dati, foto, giocatore).
class RegistrationData {
  const RegistrationData({
    required this.firstName,
    required this.lastName,
    required this.birthYear,
    required this.cardName,
    required this.motto,
    required this.teams,
    required this.direttivo,
    required this.direttivoPassword,
    required this.direttivoRoles,
    required this.fieldPosition,
    required this.shirtNumber,
    required this.platform,
    this.clubPassword = '',
    this.overall,
    this.playStyle,
  });

  final String firstName;
  final String lastName;
  final int birthYear;
  final String cardName;
  final String? motto;
  final Set<Team> teams;
  final bool direttivo;
  final String? direttivoPassword;
  final List<DirettivoRole> direttivoRoles;
  final String fieldPosition;
  final int? shirtNumber;
  final GamePlatform? platform;

  /// Password di iscrizione al club: la scrive qui chi non l'ha data creando l'account
  /// (login social, account nati prima della regola). Vuota se non serve.
  final String clubPassword;

  /// L'overall dichiarato da chi entra (quello del suo giocatore in Pro Clubs): vale
  /// solo alla registrazione, poi lo cambia il Direttivo. null = lo decide il server (60).
  final int? overall;

  /// Lo stile di gioco scelto (un archetipo), o null.
  final String? playStyle;

  Map<String, dynamic> toParams() => {
    'p_first_name': firstName,
    'p_last_name': lastName,
    'p_birth_year': birthYear,
    'p_display_name': cardName,
    'p_motto': motto,
    'p_teams': teamsToJson(teams),
    'p_direttivo': direttivo,
    'p_direttivo_password': direttivo ? direttivoPassword : null,
    'p_direttivo_roles': direttivo
        ? [for (final r in direttivoRoles) r.name]
        : <String>[],
    'p_field_position': fieldPosition,
    'p_shirt_number': shirtNumber,
    'p_platform': platform?.name,
    // Il volto disegnato non c'è più: la foto si carica a parte (passo 2). Il
    // parametro resta per la firma della funzione sul server.
    'p_face': null,
    'p_club_password': clubPassword,
    'p_overall': overall,
    'p_play_style': playStyle,
    // Senza la casella spuntata qui non si arriva: il server la scrive con la data.
    'p_terms_version': termsVersion,
  };
}

/// I parametri che le versioni precedenti di `complete_registration` non conoscono,
/// dal più recente: se il database non è ancora aggiornato si riprova togliendoli.
const _newerParams = [
  ['p_terms_version'],
  ['p_overall', 'p_play_style'],
  ['p_club_password'],
];

abstract class RegistrationRepository {
  /// Salva i dati (funzione `complete_registration`); il ruolo arriva accettando il regolamento.
  Future<void> complete(RegistrationData data);

  /// Cambia la password del club con cui si entra nel Direttivo (solo Direttivo).
  Future<void> changeDirettivoPassword(String current, String next);
}

final registrationRepositoryProvider = Provider<RegistrationRepository>((ref) {
  if (AppConfig.isDemo) return DemoRegistrationRepository();
  return _SupabaseRegistrationRepository(ref);
});

class _SupabaseRegistrationRepository implements RegistrationRepository {
  _SupabaseRegistrationRepository(this._ref);
  final Ref _ref;

  @override
  Future<void> complete(RegistrationData data) async {
    final client = _ref.read(supabaseProvider);
    final params = data.toParams();
    Object? result;
    for (var older = 0; ; older++) {
      try {
        result = await client.rpc('complete_registration', params: params);
        break;
      } catch (e) {
        // Database non ancora aggiornato (senza i Termini, prima ancora senza overall e
        // stile o senza la password del club): come prima, senza quei parametri.
        if (!isMissingFunction(e) || older >= _newerParams.length) rethrow;
        _newerParams[older].forEach(params.remove);
      }
    }
    // Le password sbagliate non sono errori del database (così i tentativi restano
    // contati per il limite di 5 ogni 15 minuti): arrivano come risposta.
    switch (result) {
      case 'password_errata':
        throw const RegistrationError('Password del Direttivo non corretta');
      case 'password_club_errata':
        throw const SignupGateError(wrongClubPasswordText);
      case 'iscrizioni_chiuse':
        throw const SignupGateError(signupsClosedText);
    }
  }

  @override
  Future<void> changeDirettivoPassword(String current, String next) async {
    await _ref
        .read(supabaseProvider)
        .rpc(
          'set_direttivo_password',
          params: {'p_current': current, 'p_new': next},
        );
  }
}

class DemoRegistrationRepository implements RegistrationRepository {
  /// Password del Direttivo della sola demo: quella vera esiste solo come hash sul
  /// server e non va mai scritta nel codice.
  static const direttivoPassword = 'demo-direttivo';

  RegistrationData? last;
  String? newPassword;

  /// Password di iscrizione da chiedere (null = non serve, come nella demo).
  String? clubPassword;

  /// Come `complete_registration`: con una password sbagliata non si salva.
  @override
  Future<void> complete(RegistrationData data) async {
    if (clubPassword != null && data.clubPassword != clubPassword) {
      throw const SignupGateError(wrongClubPasswordText);
    }
    if (data.direttivo &&
        data.direttivoPassword != (newPassword ?? direttivoPassword)) {
      throw const RegistrationError('Password del Direttivo non corretta');
    }
    last = data;
  }

  @override
  Future<void> changeDirettivoPassword(String current, String next) async =>
      newPassword = next;
}

/// Errore della registrazione con il testo già pronto da mostrare.
class RegistrationError extends AppError {
  const RegistrationError(super.message);
}

/// Testo comprensibile per gli errori della registrazione (le regole del database
/// parlano già italiano: "Troppi tentativi con la password del Direttivo", ...).
String friendlyRegistrationError(Object e) =>
    friendlyError(e, action: 'Salvataggio non riuscito');

/// Password del Direttivo sbagliata, o troppi tentativi: si resta al passo 3 sul campo.
bool isDirettivoPasswordError(Object e) =>
    friendlyRegistrationError(e)
        .toLowerCase()
        .contains('password del direttivo');
