// A chi arriva la notifica di un messaggio della chat: deno test supabase/functions/notify/
// Si prova la funzione intera, con il database e l'ambiente finti (nessuna chiamata esterna).

type Row = Record<string, unknown>;

const club: Row[] = ["autore", "ugo", "leo", "ivo"].map((id) => ({ id }));

/// Quante notifiche partono per [message] con [blocks] nel database.
async function pushesFor(message: Row, blocks: Row[]): Promise<number> {
  const tables: Record<string, unknown> = {
    messages: {
      id: "m1",
      kind: "user",
      body: "Ciao",
      author_id: "autore",
      channel_id: "c1",
      channels: { name: "Generale", slug: "main" },
      profiles: { display_name: "Autore" },
      ...message,
    },
    profiles: club,
    channel_mutes: [{ user_id: "ivo" }],
    member_blocks: blocks,
  };
  globalThis.fetch = (input: string | URL | Request) => {
    const url = new URL(input instanceof Request ? input.url : input);
    const table = url.pathname.split("/").pop()!;
    // Il filtro sull'autore lo fa il database: qui ci si accerta che ci sia.
    if (table === "member_blocks" && url.searchParams.get("blocked_id") !== "eq.autore") {
      throw new Error("blocchi letti senza dire di chi");
    }
    return Promise.resolve(Response.json(tables[table] ?? []));
  };
  const answer = await handler(
    new Request("https://club.invalid/notify", {
      method: "POST",
      headers: { "x-milanac-secret": "prova" },
      body: JSON.stringify({ kind: "chat_message", id: "m1" }),
    }),
  );
  return (await answer.json()).pushes;
}

let handler: (req: Request) => Promise<Response>;

const env: Record<string, string> = {
  WEBHOOK_SECRET: "prova",
  SUPABASE_URL: "https://club.invalid",
  SUPABASE_SERVICE_ROLE_KEY: "prova",
};

Deno.test("chat: chi ha bloccato l'autore non riceve la notifica, salvo gli avvisi ufficiali", async () => {
  Object.assign(Deno.env, { get: (name: string) => env[name] });
  Object.assign(Deno, { serve: (h: typeof handler) => (handler = h) });
  await import("./index.ts");
  const blocks = [{ blocker_id: "ugo" }];
  const got = {
    // L'autore e Ivo (canale silenziato) non la ricevono mai.
    nessunBlocco: await pushesFor({}, []),
    conBlocco: await pushesFor({}, blocks),
    avviso: await pushesFor({ meta: { type: "announcement" } }, blocks),
    automatico: await pushesFor({ kind: "system", author_id: null }, blocks),
    // Leo è del Direttivo ed è lui il segnalato: l'avviso va solo agli altri.
    segnalato: await pushesFor(
      { kind: "system", author_id: null, meta: { type: "report", member: "leo" } }, []),
  };
  const want = { nessunBlocco: 2, conBlocco: 1, avviso: 2, automatico: 3, segnalato: 2 };
  if (JSON.stringify(got) !== JSON.stringify(want)) {
    throw new Error(`atteso ${JSON.stringify(want)}, trovato ${JSON.stringify(got)}`);
  }
});
