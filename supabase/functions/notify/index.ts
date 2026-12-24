// Funzione "notify": invia notifiche push personali, ai telefoni tramite Firebase Cloud
// Messaging e ai browser della web app con Web Push (webpush.ts, chiavi VAPID del club).
// Viene chiamata dal database (trigger, pg_cron + pg_net) con l'intestazione x-milanac-secret.
//
// Eventi gestiti:
//   { kind: "formation", id }               → ai membri della squadra: titolare (con ruolo e le palle
//                                             inattive che batte, se c'è posto) o no; niente a chi
//                                             non gioca ed è assente (testi in formation.ts)
//   { kind: "chat_message", id }            → ai membri del canale, escluso l'autore, chi l'ha silenziato
//                                             e chi ha bloccato l'autore
//                                             (un replay della lavagna: "Nuovo schema con audio";
//                                             nella Sala Direttivo anche l'avviso di un nuovo ingresso)
//   { kind: "match_result", id }            → ai giocatori della squadra: risultato e marcatori
//   { kind: "rules", version }              → a tutti i membri: nuova versione del regolamento da accettare
//   { kind: "event", id }                   → alla squadra (o a tutti): nuovo appuntamento in calendario
//   { kind: "attendance_reminder", users }  → alle 18:00 a chi non ha ancora risposto per stasera
//                                             (serate dal lunedì al venerdì; sabato e domenica
//                                             solo con un evento in calendario)
//   { kind: "attendance_last_call", users } → alle 18:20 a chi ancora non ha risposto
//   { kind: "attendance_auto_absent", users } → alle 18:30 a chi è risultato assente senza rispondere
//   { kind: "video_proposed", id }          → al Direttivo: un giocatore propone un video
//   { kind: "video_published", id }         → a chi l'ha proposto: il video è stato pubblicato
//   { kind: "news", id }                    → aggiornamento FC 27 (a tutti) o di una console (per piattaforma)
//   { kind: "special_card", id }            → al giocatore: ha ricevuto una carta nero/oro o blu elettrico
//   { kind: "special_cards_week", match }   → alla squadra: le carte speciali della giornata
//   { kind: "voice_room", id }              → ai membri del canale: qualcuno ha aperto la stanza vocale
//   { kind: "match_reminder", id, when }    → alla squadra della partita, esclusi gli assenti:
//                                             when = party (trenta minuti prima: tutti in party,
//                                             come da regolamento), lobby (dieci minuti prima)
//                                             o chiamata (dal Direttivo, arriva sempre); ora
//                                             (un'ora prima) solo da un database prima della 0034
//   { kind: "member_approved", users }      → a chi aspettava: il Direttivo l'ha accettato nel club
//   { kind: "cleanup" }                     → nessuna notifica: rimuove dallo Storage i file in coda
//                                             (allegati della chat scaduti o eliminati)
//
// Variabili (impostate dal workflow "Funzioni"):
//   WEBHOOK_SECRET, FIREBASE_SERVICE_ACCOUNT (JSON; se manca i telefoni non ricevono notifiche)
//   VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY (generate dal workflow la prima volta; se mancano i
//   browser non ricevono notifiche)
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (fornite automaticamente da Supabase)

import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";
import { formationBody, publishedStarters, setPiecesOf } from "./formation.ts";
import { allowedEndpoint, importVapidPrivateKey, sendWebPush, Vapid, webPayload } from "./webpush.ts";

type Push = {
  userId: string;
  title: string;
  body: string;
  route: string;
  data?: Record<string, string>;
  /// Arriva anche a chi ha spento la categoria (avvisi del Direttivo, nuovi ingressi).
  always?: boolean;
};

Deno.serve(async (req) => {
  if (req.headers.get("x-milanac-secret") !== Deno.env.get("WEBHOOK_SECRET")) {
    return new Response("forbidden", { status: 403 });
  }
  const { kind, id, version, users, match, when } = await req.json();
  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { global: { fetch: loggedFetch } },
  );

  if (kind === "cleanup") return Response.json({ removed: await cleanupStorage(db) });

  let pushes: Push[] = [];
  if (kind === "formation") pushes = await formationPushes(db, id);
  else if (kind === "chat_message") pushes = await chatPushes(db, id);
  else if (kind === "match_result") pushes = await matchResultPushes(db, id);
  else if (kind === "rules") pushes = await rulesPushes(db, version);
  else if (kind === "event") pushes = await eventPushes(db, id);
  else if (kind === "attendance_reminder") pushes = attendancePushes(users, "reminder");
  else if (kind === "attendance_last_call") pushes = attendancePushes(users, "last_call");
  else if (kind === "attendance_auto_absent") pushes = attendancePushes(users, "absent");
  else if (kind === "video_proposed") pushes = await videoProposedPushes(db, id);
  else if (kind === "video_published") pushes = await videoPublishedPushes(db, id);
  else if (kind === "news") pushes = await newsPushes(db, id);
  else if (kind === "special_card") pushes = await specialCardPushes(db, id);
  else if (kind === "special_cards_week") pushes = await specialCardsWeekPushes(db, match);
  else if (kind === "voice_room") pushes = await voiceRoomPushes(db, id);
  else if (kind === "match_reminder") pushes = await matchReminderPushes(db, id, when);
  else if (kind === "member_approved") pushes = memberApprovedPushes(users);
  else return new Response("unknown kind", { status: 400 });

  const category = CATEGORY[kind];
  if (category && pushes.length > 0) pushes = await withoutMuted(db, pushes, category);

  // I browser e i telefoni sono due strade indipendenti: se una non è configurata, o
  // fallisce, l'altra spedisce lo stesso.
  let web = 0;
  try {
    web = await sendWebAll(db, pushes);
  } catch (e) {
    console.error("Notifiche ai browser non inviate:", e instanceof Error ? e.message : e);
  }
  const account = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!account) {
    return Response.json({ skipped: "firebase non configurato", pushes: pushes.length, web });
  }
  const sent = await sendAll(db, JSON.parse(account), pushes);
  return Response.json({ pushes: pushes.length, sent, web });
});

/// Le risposte d'errore del database finiscono nei log della funzione. supabase-js non le lancia:
/// una lettura sbagliata sembrerebbe una riga che non c'è, e la notifica sparirebbe in silenzio.
async function loggedFetch(input: string | URL | Request, init?: RequestInit): Promise<Response> {
  const answer = await fetch(input, init);
  // 406: la riga chiesta non c'è più, per esempio un messaggio appena eliminato.
  if (!answer.ok && answer.status !== 406) {
    const path = new URL(input instanceof Request ? input.url : input).pathname;
    console.error(`${answer.status} da ${path}: ${(await answer.clone().text()).slice(0, 300)}`);
  }
  return answer;
}

/// Notifiche che si possono spegnere in Impostazioni → Notifiche (le altre arrivano sempre).
const CATEGORY: Record<string, string> = {
  event: "presenze",
  attendance_reminder: "presenze",
  attendance_last_call: "presenze",
  attendance_auto_absent: "presenze",
  chat_message: "chat",
  voice_room: "chat",
  news: "notizie",
  match_reminder: "partite",
};

/// Toglie chi ha spento questa categoria (profiles.notify_prefs: { presenze|chat|notizie: false }).
async function withoutMuted(db: SupabaseClient, pushes: Push[], category: string): Promise<Push[]> {
  const ids = [...new Set(pushes.filter((p) => !p.always).map((p) => p.userId))];
  if (ids.length === 0) return pushes;
  const { data } = await db.from("profiles").select("id, notify_prefs").in("id", ids);
  const off = new Set(
    (data ?? []).filter((r) => r.notify_prefs?.[category] === false).map((r) => r.id),
  );
  return pushes.filter((p) => p.always || !off.has(p.userId));
}

const TEAM_NAMES: Record<string, string> = { milanac: "MILANAC", futuro: "MILANAC FUTURO" };
const PLATFORM_NAMES: Record<string, string> = { ps5: "PlayStation", xbox: "Xbox" };

/// Membri attivi del club (chi ha finito la registrazione), eventualmente di una squadra.
async function members(db: SupabaseClient, team?: string | null): Promise<{ id: string }[]> {
  let q = db.from("profiles").select("id").eq("active", true).neq("club_role", "pending");
  if (team) q = q.contains("teams", [team]);
  const { data } = await q;
  return data ?? [];
}

/// "Sabato 11 ott, 21:30" in ora italiana.
function whenRome(iso: string): string {
  const s = new Intl.DateTimeFormat("it-IT", {
    timeZone: "Europe/Rome", weekday: "long", day: "numeric", month: "short",
    hour: "2-digit", minute: "2-digit",
  }).format(new Date(iso)).replace(/\.|,/g, "");
  // "sabato 11 ott 21:30" → "Sabato 11 ott, 21:30"
  const parts = s.split(" ");
  const time = parts.pop();
  return `${parts.join(" ")}, ${time}`.replace(/^./, (c) => c.toUpperCase());
}

/// Giorno (AAAA-MM-GG) in ora italiana.
function dayRome(iso: string): string {
  const p = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Europe/Rome", year: "numeric", month: "2-digit", day: "2-digit",
  }).format(new Date(iso));
  return p;
}

// ------------------------------------------------------------------ formazione

async function formationPushes(db: SupabaseClient, formationId: string): Promise<Push[]> {
  const { data: f } = await db
    .from("formations").select("team, module, published_module, published_players")
    .eq("id", formationId).single();
  if (!f) return [];
  const team = f.team ?? "milanac";
  const teamName = TEAM_NAMES[team] ?? "MILANAC";
  const { data: slots } = await db
    .from("formation_slots").select("slot_index, label, player_id").eq("formation_id", formationId);
  const starters = publishedStarters(f, slots ?? []);
  // Chi batte le palle inattive (migrazione 0035). A parte: senza la colonna (database non
  // ancora aggiornato) la lettura non riesce e le notifiche partono come prima.
  const { data: pieces } = await db
    .from("formations").select("published_set_pieces").eq("id", formationId).maybeSingle();
  const takers = (pieces?.published_set_pieces ?? {}) as Record<string, string>;
  // Chi stasera non c'è, anche solo perché non ha risposto entro le 18:30.
  const { data: absent } = await db
    .from("attendance").select("player_id")
    .eq("date", dayRome(new Date().toISOString())).eq("status", "assente");
  const out = new Set((absent ?? []).map((a) => a.player_id));
  // Solo i giocatori di quella squadra (chi è in entrambe riceve entrambe le formazioni).
  return (await members(db, team)).flatMap((m) => {
    const body = formationBody({
      role: starters.get(m.id),
      setPieces: setPiecesOf(takers, m.id),
      absent: out.has(m.id),
      teamName,
    });
    return body === null ? [] : [{
      userId: m.id,
      title: `📋 ${teamName}: formazione pubblicata`,
      body,
      route: `/formazione?squadra=${team}`,
      data: { team },
    }];
  });
}

// ------------------------------------------------------------------ risultato

async function matchResultPushes(db: SupabaseClient, matchId: string): Promise<Push[]> {
  const { data: match } = await db
    .from("matches").select("id, team, opponent, home, goals_for, goals_against").eq("id", matchId).single();
  if (!match || match.goals_for == null || match.goals_against == null) return [];
  const team = match.team ?? "milanac";
  const us = TEAM_NAMES[team] ?? "MILANAC";
  const score = match.home
    ? `${us} ${match.goals_for}–${match.goals_against} ${match.opponent}`
    : `${match.opponent} ${match.goals_against}–${match.goals_for} ${us}`;
  return (await members(db, team)).map((m) => ({
    userId: m.id,
    title: `⚽ ${score}`,
    body: "Risultato registrato: guarda marcatori e highlights.",
    route: `/partita/${match.id}`,
    data: { match: match.id },
  }));
}

// ------------------------------------------------------------------ regolamento

async function rulesPushes(db: SupabaseClient, version: number | undefined): Promise<Push[]> {
  const label = version ? `Versione ${version}` : "Nuova versione";
  return (await members(db)).map((m) => ({
    userId: m.id,
    title: "📜 Nuovo regolamento del club",
    body: `${label}: al prossimo accesso leggilo e accettalo per continuare.`,
    route: "/regolamento",
  }));
}

// ------------------------------------------------------------------ eventi

async function eventPushes(db: SupabaseClient, eventId: string): Promise<Push[]> {
  const { data: e } = await db
    .from("events").select("id, type, title, starts_at, team, location").eq("id", eventId).single();
  if (!e) return [];
  const teamName = e.team ? TEAM_NAMES[e.team] ?? "MILANAC" : "tutto il club";
  const kind = ({ torneo: "Partita ufficiale", amichevole: "Amichevole", allenamento: "Allenamento",
    riunione: "Riunione" } as Record<string, string>)[e.type] ?? "Evento";
  const day = dayRome(e.starts_at);
  return (await members(db, e.team)).map((m) => ({
    userId: m.id,
    title: `📅 ${kind} · ${teamName}`,
    body: `${whenRome(e.starts_at)}: ${e.title}${e.location ? ` · ${e.location}` : ""}`,
    route: e.type === "riunione" ? "/calendario" : `/presenze?giorno=${day}`,
    data: { event: e.id, day },
  }));
}

// ------------------------------------------------------------------ promemoria partita

/// "21:30" in ora italiana.
function timeRome(iso: string): string {
  return new Intl.DateTimeFormat("it-IT", {
    timeZone: "Europe/Rome", hour: "2-digit", minute: "2-digit",
  }).format(new Date(iso));
}

async function matchReminderPushes(db: SupabaseClient, eventId: string, when: unknown): Promise<Push[]> {
  const { data: e } = await db
    .from("events").select("id, title, starts_at, team, party_code").eq("id", eventId).single();
  if (!e) return [];
  // Chi ha già detto che non c'è non riceve i promemoria della serata.
  const day = dayRome(e.starts_at);
  const { data: absent } = await db
    .from("attendance").select("player_id").eq("date", day).eq("status", "assente");
  const out = new Set((absent ?? []).map((a) => a.player_id));
  const time = timeRome(e.starts_at);
  const body = `${e.title} alle ${time}${e.party_code ? ` · Party: ${e.party_code}` : ""}`;
  const minutes = Math.round((new Date(e.starts_at).getTime() - Date.now()) / 60000);
  // I convocati si presentano in party trenta minuti prima (regolamento). "ora" (un'ora
  // prima, con il titolo di prima) lo manda il database finché non ha la migrazione 0034: i
  // workflow Database e Funzioni partono ognuno per conto suo e, se questa funzione arriva
  // prima, quei promemoria non devono andare persi. Si può togliere (con il suo test in
  // test/promemoria_partita_test.dart) quando la 0034 è in produzione.
  const title = when === "party"
    ? `⏰ Tra ${minutes >= 25 ? 30 : Math.max(minutes, 1)} minuti si gioca: tutti in party!`
    : when === "ora"
    ? (minutes >= 50 ? "⚽ Tra un'ora si gioca" : `⚽ Tra ${Math.max(minutes, 1)} minuti si gioca`)
    : when === "lobby"
    ? "🎮 Tutti in lobby!"
    : when === "chiamata"
    ? "📣 Il Direttivo vi chiama in lobby"
    : null;
  if (!title) return [];
  return (await members(db, e.team))
    .filter((m) => !out.has(m.id))
    .map((m) => ({
      userId: m.id,
      title,
      body,
      route: "/",
      data: { event: e.id },
      always: when === "chiamata",
    }));
}

// ------------------------------------------------------------------ presenze (18:00 e 18:30)

function attendancePushes(users: unknown, what: "reminder" | "last_call" | "absent"): Push[] {
  const ids = Array.isArray(users) ? users.filter((u) => typeof u === "string") as string[] : [];
  return ids.map((userId) => what === "reminder"
    ? {
      userId,
      title: "⚽ Ci sei stasera?",
      body: "Rispondi entro le 18:30: presente, in ritardo o assente.",
      route: "/presenze",
    }
    : what === "last_call"
    ? {
      userId,
      title: "⏰ Ultimi 10 minuti per le presenze",
      body: "Alle 18:30 chi non ha risposto risulta assente. Segnati ora.",
      route: "/presenze",
    }
    : {
      userId,
      title: "Stasera risulti assente",
      body: "Non hai risposto entro le 18:30. Se è un errore, avvisa il Direttivo.",
      route: "/presenze",
    });
}

// ------------------------------------------------------------------ ingresso accettato

/// Il Direttivo ha accettato la richiesta d'ingresso: lo sa chi aspettava.
function memberApprovedPushes(users: unknown): Push[] {
  const ids = Array.isArray(users) ? users.filter((u) => typeof u === "string") as string[] : [];
  return ids.map((userId) => ({
    userId,
    title: "✅ Sei nel club!",
    body: "Il Direttivo ha accettato la tua richiesta. Apri l'app ed entra.",
    route: "/",
    always: true,
  }));
}

// ------------------------------------------------------------------ Mondo Proclub

async function videoProposedPushes(db: SupabaseClient, linkId: string): Promise<Push[]> {
  // Verso i profili c'è più di un legame (chi propone e chi pubblica): va detto quale, altrimenti
  // il database rifiuta la lettura. Lo controlla tools/db/test/funzioni_check.py.
  const { data: v } = await db
    .from("shared_links")
    .select("id, title, profiles!shared_links_created_by_fkey(display_name)")
    .eq("id", linkId).single();
  if (!v) return [];
  // deno-lint-ignore no-explicit-any
  const author = (v as any).profiles?.display_name ?? "Un giocatore";
  const { data: direttivo } = await db
    .from("profiles").select("id").eq("active", true).eq("club_role", "direttivo");
  return (direttivo ?? []).map((m) => ({
    userId: m.id,
    title: "🎬 Video proposto per Mondo Proclub",
    body: `${author} propone: ${v.title}`,
    route: "/mondo",
    data: { video: v.id },
  }));
}

async function videoPublishedPushes(db: SupabaseClient, linkId: string): Promise<Push[]> {
  const { data: v } = await db
    .from("shared_links").select("id, title, created_by, published_by").eq("id", linkId).single();
  if (!v || !v.created_by || v.created_by === v.published_by) return [];
  // Chi nel frattempo è uscito dal club non riceve più avvisi.
  const { data: author } = await db
    .from("profiles").select("active, club_role").eq("id", v.created_by).maybeSingle();
  if (!author?.active || author.club_role === "pending") return [];
  return [{
    userId: v.created_by,
    title: "🎬 Il tuo video è stato pubblicato",
    body: `${v.title} è ora in Mondo Proclub.`,
    route: "/mondo",
    data: { video: v.id },
  }];
}

// ------------------------------------------------------------------ notizie

async function newsPushes(db: SupabaseClient, newsId: number): Promise<Push[]> {
  const { data: n } = await db
    .from("news").select("id, title, category, platform").eq("id", newsId).single();
  if (!n) return [];
  if (n.category === "aggiornamenti") {
    return (await members(db)).map((m) => ({
      userId: m.id,
      title: "🔄 Nuovo aggiornamento FC 27",
      body: `${n.title} — aggiorna il gioco prima del match!`,
      route: "/mondo?scheda=notizie",
    }));
  }
  if (n.category === "console" && n.platform) {
    const { data: owners } = await db
      .from("profiles").select("id").eq("active", true).neq("club_role", "pending")
      .eq("platform", n.platform);
    return (owners ?? []).map((m) => ({
      userId: m.id,
      title: `🎮 Aggiornamento ${PLATFORM_NAMES[n.platform] ?? n.platform}`,
      body: n.title,
      route: "/mondo?scheda=notizie",
    }));
  }
  return [];
}

// ------------------------------------------------------------------ chat

// Le notifiche dei messaggi automatici (meta.type): titolo e pagina che aprono, se diversi
// da canale e chat; `official` arriva anche a chi ha spento gli avvisi della chat, `silent`
// non parte (chi deve saperlo riceve già la sua). Gli stessi tipi, con l'icona, sono
// nell'app: lib/features/chat/system_messages.dart.
const SYSTEM_PUSHES: Record<
  string,
  { title?: string; route?: string; official?: boolean; silent?: boolean }
> = {
  new_member: { official: true },
  results_reminder: {
    title: "🏁 Risultati di stasera",
    route: "/partite?scheda=risultati",
    official: true,
  },
  join_request: { title: "🙋 Richiesta d'ingresso", route: "/direttivo/rosa", official: true },
  club_break: { title: "⏸️ Serate del club", route: "/partite", official: true },
  // Spostata, oppure con un altro avversario o un'altra squadra: lo dice il testo.
  event_moved: { title: "📅 Cambia una partita", route: "/partite", official: true },
  event_cancelled: { title: "❌ Partita annullata", route: "/partite", official: true },
  lobby_call: { silent: true },
  late_change: { title: "🙅 Cambio di programma", route: "/presenze", official: true },
  report: { title: "🚩 Segnalazione", route: "/direttivo/segnalazioni", official: true },
};

async function chatPushes(db: SupabaseClient, messageId: string): Promise<Push[]> {
  const { data: msg } = await db
    .from("messages")
    .select("id, kind, body, image_path, audio_path, meta, author_id, channel_id, channels!messages_channel_id_fkey(name, slug, team, direttivo_only), profiles!messages_author_id_fkey(display_name)")
    .eq("id", messageId).single();
  if (!msg) return [];
  // deno-lint-ignore no-explicit-any
  const channel = (msg as any).channels;
  // deno-lint-ignore no-explicit-any
  const author = (msg as any).profiles?.display_name ?? "MILANAC";
  // I canali riservati (Sala Direttivo) notificano solo il Direttivo; quelli di squadra solo la squadra.
  let membersQuery = db.from("profiles").select("id").eq("active", true);
  if (channel?.direttivo_only) membersQuery = membersQuery.eq("club_role", "direttivo");
  else {
    membersQuery = membersQuery.neq("club_role", "pending");
    if (channel?.team) membersQuery = membersQuery.contains("teams", [channel.team]);
  }
  const { data: members } = await membersQuery;
  const { data: mutes } = await db
    .from("channel_mutes").select("user_id").eq("channel_id", msg.channel_id);
  const muted = new Set((mutes ?? []).map((m) => m.user_id));
  // Chi ha bloccato l'autore non riceve i suoi messaggi; gli avvisi ufficiali sì.
  if (msg.kind === "user" && msg.meta?.type !== "announcement" && msg.author_id) {
    const { data: blocks } = await db
      .from("member_blocks").select("blocker_id").eq("blocked_id", msg.author_id);
    for (const b of blocks ?? []) muted.add(b.blocker_id);
  }
  // L'avviso di una segnalazione non arriva a chi è segnalato, se c'è un altro a cui tocca (0051).
  if (msg.kind === "system" && msg.meta?.type === "report" && (members ?? []).length > 1) {
    muted.add(msg.meta.member);
  }
  // Gli avvisi ufficiali arrivano anche a chi ha spento le notifiche della chat
  // (il silenzio esplicito del singolo canale invece vale sempre).
  const auto = msg.kind === "system" ? SYSTEM_PUSHES[msg.meta?.type] : undefined;
  if (auto?.silent) return [];
  const official = msg.meta?.type === "announcement" || auto?.official === true;
  const text = msg.meta?.type === "replay"
    ? `🎬 Nuovo schema con audio${msg.meta?.title ? `: ${msg.meta.title}` : ""}`
    : msg.meta?.type === "poll"
    ? `📊 Sondaggio: ${msg.body?.trim() ?? ""}`
    : msg.body?.trim() || (msg.image_path ? "📷 Foto" : msg.audio_path ? "🎤 Messaggio vocale" : "");
  return (members ?? [])
    .filter((m) => m.id !== msg.author_id && !muted.has(m.id))
    .map((m) => ({
      userId: m.id,
      // I messaggi automatici contengono già il nome.
      title: msg.meta?.type === "announcement"
        ? `📣 Avviso del Direttivo · ${author}`
        : msg.kind === "system"
        ? auto?.title ?? `#${channel?.name ?? "chat"}`
        : `#${channel?.name ?? "chat"} · ${author}`,
      body: text.length > 140 ? text.slice(0, 137) + "…" : text,
      // Il promemoria dei risultati porta dritto dove si inseriscono, la richiesta
      // d'ingresso dove si accetta.
      route: auto?.route ?? `/chat/${channel?.slug ?? ""}`,
      // L'id serve all'app aperta per non avvisare due volte (ha già il tempo reale).
      data: { channel: channel?.slug ?? "", message: msg.id },
      always: official,
    }));
}

// ------------------------------------------------------------------ carte speciali

const REPARTO_NAMES: Record<string, string> = {
  POR: "portiere", DIF: "difensore", CEN: "centrocampista", ATT: "attaccante",
};

async function specialCardPushes(db: SupabaseClient, cardId: string): Promise<Push[]> {
  const { data: c } = await db
    .from("special_cards").select("id, player_id, kind, reparto, bonus, reason").eq("id", cardId).single();
  if (!c) return [];
  const bonus = `+${c.bonus}`;
  return [c.kind === "blu"
    ? {
      userId: c.player_id,
      title: "⚡ Carta blu elettrico!",
      body: `${c.reason ?? "Prestazione da ricordare"}: la tua carta è blu elettrico (${bonus}) per una settimana.`,
      route: "/carta",
      data: { card: c.id },
    }
    : {
      userId: c.player_id,
      title: "🏅 Carta nero/oro della settimana",
      body: `Hai ricevuto la carta nero/oro della settimana (${bonus}) come ${REPARTO_NAMES[c.reparto] ?? c.reparto}. Vale 7 giorni!`,
      route: "/carta",
      data: { card: c.id },
    }];
}

async function specialCardsWeekPushes(db: SupabaseClient, matchId: string): Promise<Push[]> {
  const { data: m } = await db.from("matches").select("id, team").eq("id", matchId).single();
  if (!m) return [];
  const { data: msg } = await db
    .from("messages").select("body").eq("kind", "system")
    .eq("meta->>type", "special_cards").eq("meta->>match", matchId).maybeSingle();
  // "Carte speciali della 3ª giornata (MILANAC 3–1 Rivali): POR Rossi +5, …"
  const body = msg?.body ?? "Guarda chi ha la carta speciale di questa settimana.";
  const title = body.match(/^Carte speciali ([^(]+)/)?.[1]?.trim();
  return (await members(db, m.team)).map((u) => ({
    userId: u.id,
    title: `🏅 Carte speciali ${title ?? "della giornata"}`,
    body: body.replace(/^Carte speciali [^:]*: /, ""),
    route: "/carte-speciali",
    data: { match: m.id },
  }));
}

// ------------------------------------------------------------------ stanza vocale

async function voiceRoomPushes(db: SupabaseClient, roomId: string): Promise<Push[]> {
  const { data: room } = await db
    .from("voice_rooms")
    .select("id, channel_id, opened_by, channels!voice_rooms_channel_id_fkey(name, slug, team, direttivo_only), profiles!voice_rooms_opened_by_fkey(display_name)")
    .eq("id", roomId).single();
  if (!room) return [];
  // deno-lint-ignore no-explicit-any
  const channel = (room as any).channels;
  // deno-lint-ignore no-explicit-any
  const opener = (room as any).profiles?.display_name ?? "Un compagno";
  let q = db.from("profiles").select("id").eq("active", true);
  if (channel?.direttivo_only) q = q.eq("club_role", "direttivo");
  else {
    q = q.neq("club_role", "pending");
    if (channel?.team) q = q.contains("teams", [channel.team]);
  }
  const { data: members } = await q;
  const { data: mutes } = await db
    .from("channel_mutes").select("user_id").eq("channel_id", room.channel_id);
  const muted = new Set((mutes ?? []).map((m) => m.user_id));
  // Chi ha bloccato chi apre la stanza non riceve il suo invito, come per i messaggi.
  const { data: blocks } = await db
    .from("member_blocks").select("blocker_id").eq("blocked_id", room.opened_by);
  for (const b of blocks ?? []) muted.add(b.blocker_id);
  return (members ?? [])
    .filter((m) => m.id !== room.opened_by && !muted.has(m.id))
    .map((m) => ({
      userId: m.id,
      title: `🎧 Stanza vocale aperta in #${channel?.name ?? "chat"}`,
      body: `${opener} ha aperto la stanza: entra con un tocco.`,
      route: `/chat/${channel?.slug ?? ""}?stanza=1`,
      data: { channel: channel?.slug ?? "", voice: room.id },
    }));
}

// ------------------------------------------------------------------ pulizia dello Storage

/// Rimuove i file in coda (storage_cleanup); le righe restano se la rimozione fallisce. A gruppi
/// di cento: i percorsi vanno nell'indirizzo della richiesta, che non può essere troppo lungo.
async function cleanupStorage(db: SupabaseClient): Promise<number> {
  const { data: rows } = await db.from("storage_cleanup").select("bucket, path").limit(1000);
  let removed = 0;
  for (const bucket of new Set((rows ?? []).map((r) => r.bucket))) {
    const paths = (rows ?? []).filter((r) => r.bucket === bucket).map((r) => r.path);
    for (let i = 0; i < paths.length; i += 100) {
      const group = paths.slice(i, i + 100);
      if ((await db.storage.from(bucket).remove(group)).error) continue;
      const { error } = await db.from("storage_cleanup")
        .delete().eq("bucket", bucket).in("path", group);
      if (!error) removed += group.length;
    }
  }
  return removed;
}

// ------------------------------------------------------------------ browser (Web Push)

/// Spedisce le notifiche ai browser iscritti dei destinatari (tabella web_push_subscriptions).
/// Le iscrizioni che il servizio push dice sparite (404, 410) si cancellano.
async function sendWebAll(db: SupabaseClient, pushes: Push[]): Promise<number> {
  const publicKey = Deno.env.get("VAPID_PUBLIC_KEY");
  const privateKey = Deno.env.get("VAPID_PRIVATE_KEY");
  if (!publicKey || !privateKey || pushes.length === 0) return 0;
  const { data: subs, error } = await db
    .from("web_push_subscriptions").select("endpoint, p256dh, auth, user_id")
    .in("user_id", [...new Set(pushes.map((p) => p.userId))]);
  // Tabella non ancora creata (migrazione da applicare): niente browser, senza errori.
  if (error || !subs || subs.length === 0) return 0;
  const vapid: Vapid = {
    publicKey,
    privateKey: await importVapidPrivateKey(privateKey),
    subject: "https://milanacproclub.vercel.app",
  };
  let sent = 0;
  for (const p of pushes) {
    const payload = webPayload(p);
    for (const s of subs.filter((s) => s.user_id === p.userId)) {
      if (!allowedEndpoint(s.endpoint)) continue;
      try {
        const res = await sendWebPush(s, payload, vapid);
        if (res.ok) sent++;
        else if (res.status === 404 || res.status === 410) {
          // Notifiche tolte dal browser, o browser non più usato.
          await db.from("web_push_subscriptions").delete().eq("endpoint", s.endpoint);
        }
        await res.body?.cancel();
      } catch (_) {
        // Servizio push non raggiungibile: questa notifica si perde, le altre no.
      }
    }
  }
  return sent;
}

// ------------------------------------------------------------------ FCM

async function sendAll(db: SupabaseClient, account: ServiceAccount, pushes: Push[]): Promise<number> {
  if (pushes.length === 0) return 0;
  const { data: tokens } = await db
    .from("device_tokens").select("token, user_id").in("user_id", pushes.map((p) => p.userId));
  const accessToken = await googleAccessToken(account);
  let sent = 0;
  for (const p of pushes) {
    for (const t of (tokens ?? []).filter((t) => t.user_id === p.userId)) {
      const res = await fetch(
        `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
        {
          method: "POST",
          headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
          body: JSON.stringify({
            message: {
              token: t.token,
              notification: { title: p.title, body: p.body },
              // FCM accetta solo testi nei dati.
              data: Object.fromEntries(
                Object.entries({ route: p.route, ...(p.data ?? {}) }).map(([k, v]) => [k, String(v)]),
              ),
              android: { priority: "high", notification: { color: "#D6B354" } },
              apns: { payload: { aps: { sound: "default" } } },
            },
          }),
        },
      );
      if (res.ok) sent++;
      else if (await isDeadToken(res)) {
        // App disinstallata o token non più valido: lo rimuoviamo.
        await db.from("device_tokens").delete().eq("token", t.token);
      }
    }
  }
  return sent;
}

/// Il token non vale più solo se FCM lo dice (UNREGISTERED o token non valido):
/// un 400 per un messaggio sbagliato non deve cancellare i token di tutti.
async function isDeadToken(res: Response): Promise<boolean> {
  if (res.status !== 404 && res.status !== 400) return false;
  const err = (await res.json().catch(() => ({})))?.error ?? {};
  const codes = ((err.details ?? []) as { errorCode?: string }[]).map((d) => d.errorCode);
  if (codes.includes("UNREGISTERED")) return true;
  return res.status === 400 && /registration token/i.test(String(err.message ?? ""));
}

type ServiceAccount = { client_email: string; private_key: string; project_id: string };

async function googleAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const enc = (o: unknown) =>
    btoa(JSON.stringify(o)).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
  const unsigned = `${enc({ alg: "RS256", typ: "JWT" })}.${enc({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  })}`;
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned)));
  const jwt = `${unsigned}.${btoa(String.fromCharCode(...sig)).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_")}`;
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: jwt }),
  });
  const json = await res.json();
  if (!json.access_token) throw new Error(`OAuth Google fallito: ${JSON.stringify(json)}`);
  return json.access_token;
}
