// Prove di formation.ts: deno test supabase/functions/notify/
import { formationBody, publishedStarters, setPiecesOf, Slot } from "./formation.ts";

function equal(actual: unknown, expected: unknown, what: string) {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`${what}: atteso ${JSON.stringify(expected)}, trovato ${JSON.stringify(actual)}`);
  }
}

const slot = (slot_index: number, label: string, player_id: string | null): Slot => ({ slot_index, label, player_id });
const teamName = "MILANAC";

Deno.test("titolari: quelli pubblicati, anche se la bozza è già cambiata", () => {
  const f = {
    module: "4-4-2",
    published_module: "4-4-2",
    published_players: { "0": "neri", "9": "rossi", "5": null },
  };
  // Il Direttivo ha già tolto Rossi e messo Verdi nella bozza.
  const draft = [slot(0, "POR", "neri"), slot(5, "ES", null), slot(9, "ATT", "verdi")];
  equal([...publishedStarters(f, draft)], [["neri", "POR"], ["rossi", "ATT"]], "titolari");
});

Deno.test("la bozza ha cambiato modulo: titolare sì, un ruolo sbagliato no", () => {
  const f = { module: "3-5-2", published_module: "4-4-2", published_players: { "4": "rossi" } };
  const starters = publishedStarters(f, [slot(4, "ES", "rossi")]);
  equal([...starters], [["rossi", ""]], "ruolo non più noto");
  equal(
    formationBody({ role: starters.get("rossi"), setPieces: "", absent: false, teamName }),
    "Sei titolare. Forza MILANAC!",
    "testo senza ruolo",
  );
});

Deno.test("pubblicata da un'app vecchia, senza i titolari congelati: valgono i posti", () => {
  const f = { module: "4-4-2", published_module: null, published_players: null };
  equal([...publishedStarters(f, [slot(0, "POR", "neri"), slot(1, "TS", null)])], [["neri", "POR"]], "posti");
});

Deno.test("il testo: titolare, non titolare, assente", () => {
  const body = (role: string | undefined, absent = false, setPieces = "") =>
    formationBody({ role, setPieces, absent, teamName });
  equal(body("ATT"), "Sei titolare: ATT. Forza MILANAC!", "titolare");
  equal(body("ATT", false, "rigori"), "Sei titolare: ATT, batti rigori. Forza MILANAC!", "battitore");
  equal(body("ATT", true), "Sei titolare: ATT. Forza MILANAC!", "schierato lo stesso: lo deve sapere");
  equal(body(undefined), "Stasera non sei tra i titolari: tieniti pronto!", "non titolare");
  equal(body(undefined, true), null, "ha detto che non c'è: niente");
  const long = "rigori, punizioni e angoli da sinistra";
  equal(
    formationBody({ role: "CDC", setPieces: long, absent: false, teamName: "MILANAC FUTURO" }),
    `Sei titolare: CDC, batti ${long}. Forza MILANAC FUTURO!`,
    "entro 90 caratteri",
  );
  equal(
    formationBody({ role: "CDC", setPieces: `${long} e tutto il resto`, absent: false, teamName: "MILANAC FUTURO" }),
    "Sei titolare: CDC. Forza MILANAC FUTURO!",
    "troppo lungo: senza le palle inattive",
  );
});

Deno.test("le palle inattive di un giocatore", () => {
  const takers = { rigori: "a", punizioni: "b", angoli_sx: "b", angoli_dx: "b" };
  equal(setPiecesOf(takers, "a"), "rigori", "una");
  equal(setPiecesOf(takers, "b"), "punizioni e angoli", "i due angoli insieme");
  equal(setPiecesOf({ ...takers, angoli_dx: "a" }, "a"), "rigori e angoli da destra", "un angolo solo");
  equal(setPiecesOf(takers, "c"), "", "nessuna");
});
