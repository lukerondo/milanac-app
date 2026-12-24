import '../teams.dart';
import 'notify_prefs.dart';

enum ClubRole { direttivo, giocatore, pending }

/// Ruoli di chi fa parte del Direttivo, come nell'organigramma del regolamento (anche
/// più d'uno, senza poteri diversi: nel Direttivo tutti possono le stesse cose).
enum DirettivoRole {
  presidente('Presidente'),
  fondatore('Fondatore'),
  capitano('Capitano'),
  vicecapitano('Vice-capitano'),
  comunicazione('Resp. Comunicazioni e Marketing'),
  tecnico('Resp. Tecnico/Tattico'),
  reclutamento('Resp. Reclutamento'),
  tornei('Resp. Tornei e Amichevoli'),
  presenze('Resp. Presenze'),
  it('Resp. IT');

  const DirettivoRole(this.label);
  final String label;

  static List<DirettivoRole> parseList(Object? value) => [
    if (value is List)
      for (final v in value) ?DirettivoRole.values.asNameMap()[v],
  ];
}

class Profile {
  const Profile({
    required this.id,
    required this.displayName,
    required this.role,
    this.requestedRole = ClubRole.giocatore,
    this.active = true,
    this.gamertag,
    this.avatarUrl,
    this.teams = const {Team.milanac},
    this.firstName,
    this.lastName,
    this.birthYear,
    this.motto,
    this.direttivoRoles = const [],
    this.avatarPath,
    this.platform,
    this.fieldPosition,
    this.shirtNumber,
    this.overall,
    this.registrationCompleted = false,
    this.rulesAcceptedVersion,
    this.entryRequested = false,
    this.notifyPrefs = const NotifyPrefs(),
  });

  final String id;

  /// Nome sulla carta: è il nome con cui il membro compare in tutta l'app.
  final String displayName;
  final ClubRole role;

  /// Ruolo chiesto alla registrazione (Direttivo solo con la password del club);
  /// diventa il ruolo vero quando si accetta il regolamento.
  final ClubRole requestedRole;

  /// false se il Direttivo ha bloccato o rimosso il membro.
  final bool active;
  final String? gamertag;
  final String? avatarUrl;

  /// Squadre in cui gioca (MILANAC, MILANAC FUTURO o entrambe).
  final Set<Team> teams;

  final String? firstName;
  final String? lastName;
  final int? birthYear;
  final String? motto;
  final List<DirettivoRole> direttivoRoles;

  /// Foto caricata dalla galleria (percorso nel bucket `avatars`), null se non c'è.
  final String? avatarPath;
  final String? platform;
  final String? fieldPosition;
  final int? shirtNumber;
  final int? overall;

  /// true quando i tre passi della registrazione sono stati completati.
  final bool registrationCompleted;

  /// Ultima versione del regolamento accettata (null = mai).
  final int? rulesAcceptedVersion;

  /// Ha accettato il regolamento e chiesto di entrare: aspetta che il Direttivo lo
  /// accetti (migrazione 0044).
  final bool entryRequested;

  /// Notifiche spente dal membro (Impostazioni → Notifiche).
  final NotifyPrefs notifyPrefs;

  bool get isDirettivo => role == ClubRole.direttivo && active;
  bool get isApproved => role != ClubRole.pending && active;

  /// In attesa del Direttivo: richiesta fatta, non ancora accettato.
  bool get awaitingApproval =>
      role == ClubRole.pending && active && entryRequested;

  /// Nome e cognome (visibili al Direttivo), altrimenti il nome sulla carta.
  String get fullName {
    final parts = [
      firstName,
      lastName,
    ].whereType<String>().where((s) => s.isNotEmpty);
    return parts.isEmpty ? displayName : parts.join(' ');
  }

  /// Etichetta del ruolo nel club, con le etichette del Direttivo.
  String get roleLabel {
    if (role == ClubRole.direttivo) {
      final tags = direttivoRoles.map((r) => r.label).join(', ');
      return tags.isEmpty ? 'Direttivo' : 'Direttivo · $tags';
    }
    return role == ClubRole.giocatore ? 'Giocatore' : 'Registrazione in corso';
  }

  factory Profile.fromMap(Map<String, dynamic> m) => Profile(
    id: m['id'] as String,
    displayName: (m['display_name'] as String?) ?? 'Giocatore',
    gamertag: m['gamertag'] as String?,
    avatarUrl: m['avatar_url'] as String?,
    active: (m['active'] as bool?) ?? true,
    role: parseRole(m['club_role'], ClubRole.pending),
    requestedRole: parseRole(m['requested_role'], ClubRole.giocatore),
    teams: Team.parseSet(m['teams']),
    firstName: m['first_name'] as String?,
    lastName: m['last_name'] as String?,
    birthYear: (m['birth_year'] as num?)?.toInt(),
    motto: m['motto'] as String?,
    direttivoRoles: DirettivoRole.parseList(m['direttivo_roles']),
    avatarPath: m['avatar_path'] as String?,
    platform: m['platform'] as String?,
    fieldPosition: m['field_position'] as String?,
    shirtNumber: (m['shirt_number'] as num?)?.toInt(),
    overall: (m['overall'] as num?)?.toInt(),
    registrationCompleted: m['registration_completed_at'] != null,
    rulesAcceptedVersion: (m['rules_accepted_version'] as num?)?.toInt(),
    // Prima della migrazione 0044 la colonna non c'è: nessuna richiesta.
    entryRequested: m['entry_requested_at'] != null,
    // Colonna nuova (migrazione 0024): se manca valgono tutte attive.
    notifyPrefs: NotifyPrefs.fromJson(m['notify_prefs']),
  );

  /// Lo stesso profilo con altre preferenze delle notifiche.
  Profile withNotifyPrefs(NotifyPrefs prefs) => Profile(
    id: id,
    displayName: displayName,
    role: role,
    requestedRole: requestedRole,
    active: active,
    gamertag: gamertag,
    avatarUrl: avatarUrl,
    teams: teams,
    firstName: firstName,
    lastName: lastName,
    birthYear: birthYear,
    motto: motto,
    direttivoRoles: direttivoRoles,
    avatarPath: avatarPath,
    platform: platform,
    fieldPosition: fieldPosition,
    shirtNumber: shirtNumber,
    overall: overall,
    registrationCompleted: registrationCompleted,
    rulesAcceptedVersion: rulesAcceptedVersion,
    entryRequested: entryRequested,
    notifyPrefs: prefs,
  );

  static const demo = Profile(
    id: 'demo',
    displayName: 'Demo Direttivo',
    firstName: 'Demo',
    lastName: 'Direttivo',
    gamertag: 'MILANAC_Demo',
    role: ClubRole.direttivo,
    direttivoRoles: [DirettivoRole.capitano, DirettivoRole.presenze],
    platform: 'ps5',
    registrationCompleted: true,
    rulesAcceptedVersion: 1,
  );
}

ClubRole parseRole(Object? value, ClubRole fallback) =>
    ClubRole.values.asNameMap()[value] ?? fallback;
