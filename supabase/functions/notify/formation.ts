// A chi arriva la notifica "formazione pubblicata" e che cosa dice. Usato dalla funzione
// notify; provato in formation_test.ts.

/// Una riga di `formations`: la formazione pubblicata è "congelata" in published_*.
export type Published = {
  module: string;
  published_module: string | null;
  published_players: Record<string, string | null> | null;
};

/// Un posto di `formation_slots`: è la bozza, che può cambiare appena dopo la pubblicazione.
export type Slot = { slot_index: number; label: string; player_id: string | null };

/// I titolari pubblicati con il loro ruolo. Il ruolo è scritto solo nella bozza: se intanto
/// ha cambiato modulo non si sa più ("") e si dice soltanto che è titolare.
export function publishedStarters(f: Published, slots: Slot[]): Map<string, string> {
  const starters = new Map<string, string>();
  if (!f.published_players) {
    // Pubblicata da un'app di prima dei titolari "congelati".
    for (const s of slots) if (s.player_id) starters.set(s.player_id, s.label);
    return starters;
  }
  const sameModule = (f.published_module ?? f.module) === f.module;
  for (const [slot, player] of Object.entries(f.published_players)) {
    if (!player) continue;
    const label = sameModule ? slots.find((s) => s.slot_index === Number(slot))?.label : null;
    starters.set(player, label ?? "");
  }
  return starters;
}

/// Il testo per un giocatore della squadra; null = nessuna notifica: chi non gioca e ha già
/// detto che stasera non c'è. [role] è il suo ruolo tra i titolari (undefined = non titolare).
export function formationBody(
  { role, setPieces, absent, teamName }: {
    role: string | undefined;
    setPieces: string;
    absent: boolean;
    teamName: string;
  },
): string | null {
  if (role === undefined) {
    return absent ? null : "Stasera non sei tra i titolari: tieniti pronto!";
  }
  const starter = role ? `Sei titolare: ${role}` : "Sei titolare";
  // Che cosa batte solo se c'è posto (al massimo 90 caratteri).
  const withSetPieces = `${starter}, batti ${setPieces}. Forza ${teamName}!`;
  return setPieces && withSetPieces.length <= 90 ? withSetPieces : `${starter}. Forza ${teamName}!`;
}

/// "rigori, punizioni e angoli": le palle inattive che batte [playerId] ("" se nessuna).
export function setPiecesOf(takers: Record<string, string>, playerId: string): string {
  const sx = takers.angoli_sx === playerId, dx = takers.angoli_dx === playerId;
  const roles = [
    ...(takers.rigori === playerId ? ["rigori"] : []),
    ...(takers.punizioni === playerId ? ["punizioni"] : []),
    ...(sx && dx ? ["angoli"] : sx ? ["angoli da sinistra"] : dx ? ["angoli da destra"] : []),
  ];
  return roles.length < 2 ? roles.join("") : `${roles.slice(0, -1).join(", ")} e ${roles[roles.length - 1]}`;
}
