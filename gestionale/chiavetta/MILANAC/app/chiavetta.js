/* MILANAC, gestionale delle partite: la chiavetta vista dalla pagina.
   Una pagina aperta da una cartella può leggere i file, ma per scriverne uno (o per cercare i video
   da sola) deve chiedere il permesso: qui stanno le richieste, le modifiche e i file aggiunti. */
(function (radice) {
  'use strict';
  const { Dati } = radice;
  const CHIAVE = 'milanac.modifiche';

  // ---------------------------------------------------------------- modifiche (tipo di partita, avversario...)

  const nellaMemoria = () => {
    try { return JSON.parse(localStorage.getItem(CHIAVE)) || {}; } catch (e) { return {}; }
  };
  let sullaChiavetta = {};
  /** Le modifiche salvate sulla chiavetta, lette dal testo che ci ha messo l'avvio. */
  function leggi(testo) {
    try { sullaChiavetta = JSON.parse(testo) || {}; } catch (e) { sullaChiavetta = {}; }
  }

  const recente = (a, b) => (!b || (a && String(a.quando) >= String(b.quando)) ? a : b);
  /** Due gruppi di modifiche in uno: per ogni video vale l'ultima. */
  function unisci(uno, due) {
    const a = uno.video || {};
    const b = due.video || {};
    const video = {};
    for (const k of new Set([...Object.keys(b), ...Object.keys(a)])) video[k] = recente(a[k], b[k]);
    return { video };
  }
  /** Quelle della chiavetta e quelle fatte su questo PC. */
  const modifiche = () => unisci(nellaMemoria(), sullaChiavetta);

  /** I dati cambiati che stanno solo su questo PC. */
  function soloQui() {
    const qui = nellaMemoria().video || {};
    const la = sullaChiavetta.video || {};
    return Object.keys(qui).filter((k) => !la[k] || String(qui[k].quando) > String(la[k].quando)).length;
  }

  /** I file aggiunti a mano che aspettano il permesso di scrivere: "Tattiche/nome.pdf" → { cartella, nome, file }. */
  const inAttesa = new Map();

  /** Quante cose si perderebbero cambiando PC: dati cambiati e file aggiunti. */
  const daSalvare = () => soloQui() + inAttesa.size;

  function cambia(nomeVideo, dati) {
    const m = nellaMemoria();
    m.video = { ...m.video, [nomeVideo.toLowerCase()]: { ...dati, quando: new Date().toISOString() } };
    try { localStorage.setItem(CHIAVE, JSON.stringify(m)); return true; } catch (e) { return false; }
  }

  // ---------------------------------------------------------------- la cartella MILANAC, con il permesso di scrivere

  const puoScrivere = () => typeof radice.showDirectoryPicker === 'function';

  /** Un cassetto del browser per ricordare la cartella scelta: la volta dopo basta un sì. */
  function cassetto(azione) {
    return new Promise((ok) => {
      const r = indexedDB.open('milanac', 1);
      r.onupgradeneeded = () => r.result.createObjectStore('cose');
      r.onerror = () => ok(undefined);
      r.onsuccess = () => {
        try {
          const t = r.result.transaction('cose', 'readwrite');
          const q = azione(t.objectStore('cose'));
          t.oncomplete = () => { ok(q.result); r.result.close(); };
          t.onerror = () => { ok(undefined); r.result.close(); };
        } catch (e) { ok(undefined); r.result.close(); }
      };
    });
  }

  let aperta = null;
  async function dentroMilanac(cartella) {
    const c = async (dir) => dir.getFileHandle('Gestionale.html').then(() => dir, () => null);
    return (await c(cartella))
      || cartella.getDirectoryHandle('MILANAC').then(c, () => null);
  }

  /** La cartella MILANAC con il permesso di scrivere; null se l'utente dice di no.
      Con [chiedi] falso risponde solo se il permesso c'è già. */
  async function cartella(chiedi) {
    if (aperta) return aperta;
    if (!puoScrivere()) return null;
    const permesso = { mode: 'readwrite' };
    const vecchia = await cassetto((c) => c.get('cartella'));
    if (vecchia && vecchia.queryPermission) {
      try {
        const gia = await vecchia.queryPermission(permesso);
        if (gia === 'granted' || (chiedi && (await vecchia.requestPermission(permesso)) === 'granted')) {
          const dir = await dentroMilanac(vecchia);
          if (dir) { aperta = dir; return dir; }
        }
      } catch (e) { /* la chiavetta ha cambiato lettera: si sceglie di nuovo */ }
    }
    if (!chiedi) return null;
    let scelta;
    try { scelta = await radice.showDirectoryPicker({ id: 'milanac', ...permesso }); } catch (e) {
      if (e.name === 'AbortError') return null;
      throw e;
    }
    const dir = await dentroMilanac(scelta);
    if (!dir) throw new Error('In quella cartella non c\'è il gestionale. Scegli la cartella MILANAC, quella accanto ad Apri MILANAC.');
    aperta = dir;
    await cassetto((c) => c.put(dir, 'cartella'));
    return dir;
  }

  async function scrivi(dir, sotto, nome, contenuto) {
    const dove = await dir.getDirectoryHandle(sotto, { create: true });
    const f = await dove.getFileHandle(nome, { create: true });
    const penna = await f.createWritable();
    await penna.write(contenuto);
    await penna.close();
  }

  /** Un file della cartella, o null se non c'è. */
  async function prendi(dir, sotto, nome) {
    try { return await (await (await dir.getDirectoryHandle(sotto)).getFileHandle(nome)).getFile(); } catch (e) {
      if (e.name === 'NotFoundError') return null;
      throw e;
    }
  }
  async function uguali(a, b) {
    if (a.size !== b.size) return false;
    const [x, y] = await Promise.all([a, b].map(async (f) => new Uint8Array(await f.arrayBuffer())));
    return x.every((n, i) => n === y[i]);
  }

  /** Mette un file nella sua cartella senza perdere quello che c'era: se il nome è preso da un file diverso,
      il nuovo prende un numero. Il regolamento ha un nome fisso: si mette da parte quello di prima. */
  async function metti(dir, { cartella: sotto, nome, fisso, file }) {
    const vecchio = await prendi(dir, sotto, nome);
    if (vecchio && (await uguali(vecchio, file))) return;
    if (vecchio) {
      const [, base, coda = ''] = /^(.*?)(\.[^.]*)?$/.exec(nome);
      const daParte = fisso ? vecchio : file;
      for (let i = 2; ; i += 1) {
        const altroNome = fisso ? `${base} di prima${i > 2 ? ` (${i - 1})` : ''}${coda}` : `${base} (${i})${coda}`;
        const altro = await prendi(dir, sotto, altroNome);
        if (!altro) await scrivi(dir, sotto, altroNome, daParte);
        if (!altro || (await uguali(altro, daParte))) break;
      }
      if (!fisso) return;
    }
    await scrivi(dir, sotto, nome, file);
  }

  /** Porta nella cartella i dati cambiati su questo PC e i file in attesa, una scrittura alla volta. Falso se
      manca il permesso. */
  let ultima = Promise.resolve();
  function salva(chiedi) {
    ultima = ultima.catch(() => {}).then(() => scriviTutto(chiedi));
    return ultima;
  }
  async function scriviTutto(chiedi) {
    const dir = await cartella(chiedi);
    if (!dir) return false;
    try {
      for (const [k, f] of [...inAttesa]) { await metti(dir, f); inAttesa.delete(k); }
      if (soloQui()) {
        // Nel frattempo un altro PC può averci scritto le sue: si rileggono e si uniscono.
        const scritte = await prendi(dir, 'Dati', 'modifiche.json');
        try { if (scritte) sullaChiavetta = unisci(JSON.parse(await scritte.text()), sullaChiavetta); } catch (e) { /* rovinato: si riscrive */ }
        const tutte = modifiche();
        // L'avvio lo mette nel commento di uno script: un asterisco potrebbe chiuderlo.
        await scrivi(dir, 'Dati', 'modifiche.json', JSON.stringify(tutte, null, 1).replace(/\*/g, '\\u002a'));
        sullaChiavetta = tutte;
      }
    } catch (e) {
      // Chiavetta tolta, piena o protetta: la prossima volta si sceglie di nuovo la cartella.
      aperta = null;
      await cassetto((c) => c.delete('cartella'));
      throw e;
    }
    return true;
  }

  /** Un errore del browser detto in italiano. I nostri lo sono già. */
  function spiega(e) {
    if (e.name === 'Error') return e.message;
    if (e.name === 'SecurityError' || e.name === 'NotAllowedError') return 'Il browser non ha il permesso di scrivere in quella cartella: premi di nuovo Salva e rispondi di sì.';
    if (e.name === 'NotFoundError') return 'Non trovo più la cartella MILANAC. Se è su una chiavetta controlla che sia inserita, poi premi di nuovo Salva.';
    return 'Non riesco a scrivere nella cartella MILANAC: controlla che non sia piena o protetta, poi premi di nuovo Salva.';
  }

  // ---------------------------------------------------------------- file aggiunti a mano

  const TIPO_FILE = /\.([a-z0-9]+)$/i;

  /** Capisce che file è e che cosa contiene: resoconto, tattica, rosa o regolamento. */
  async function riconosci(file) {
    const tipo = ((TIPO_FILE.exec(file.name) || [])[1] || '').toLowerCase();
    if (tipo === 'pdf') {
      const testo = new TextDecoder('latin1').decode(await file.arrayBuffer());
      if (!testo.startsWith('%PDF')) return null;
      const dati = Dati.datiNelPdf(testo);
      const analisi = dati ? Dati.leggiAnalisi([dati])[0] : null;
      // Un resoconto senza i voti dentro (ristampato, o fatto altrove) resta un resoconto: lo dice il nome.
      return analisi || /resoconto/i.test(file.name) ? { cosa: 'resoconto', cartella: 'Resoconti', analisi } : { cosa: 'tattica', cartella: 'Tattiche' };
    }
    if (tipo === 'json') {
      const rosa = leggiRosa(await file.text());
      return rosa ? { cosa: 'rosa', cartella: 'Rosa', rosa } : null;
    }
    if (tipo === 'txt') {
      const articoli = Dati.leggiRegolamento(await file.text());
      return articoli.length ? { cosa: 'regolamento', cartella: 'Regolamento', articoli, nome: 'regolamento.txt' } : null;
    }
    return null;
  }

  /** La rosa scaricata dall'app: null se il file non è quello. */
  function leggiRosa(testo) {
    try {
      const r = JSON.parse(testo);
      if (r.tipo !== 'milanac-rosa' || !Array.isArray(r.giocatori)) return null;
      return { ...r, giocatori: r.giocatori.filter((g) => g && g.id && g.nome) };
    } catch (e) { return null; }
  }

  /** Mette il file nella cartella: vero se ci è riuscita. Senza il permesso il file aspetta il tasto Salva,
      perché dopo la finestra di scelta il browser non accetta altre domande senza un clic. */
  async function tieni(file, dove) {
    if (!puoScrivere()) return false;
    const nome = dove.nome || file.name;
    inAttesa.set(`${dove.cartella}/${nome}`, { cartella: dove.cartella, nome, fisso: !!dove.nome, file });
    return salva(false);
  }

  // ---------------------------------------------------------------- cercare i video senza l'avvio

  const VIDEO = /\.(mp4|webm|mov|m4v|mkv)$/i;

  /** Fa scegliere una cartella (la chiavetta) e ne elenca i video. null se si annulla. */
  async function cercaVideo() {
    let radiceScelta;
    try { radiceScelta = await radice.showDirectoryPicker({ id: 'video', mode: 'read' }); } catch (e) {
      if (e.name === 'AbortError') return null;
      throw e;
    }
    const video = [];
    async function dentro(dir, percorso, livello) {
      for await (const [nome, m] of dir.entries()) {
        const p = percorso ? `${percorso}/${nome}` : nome;
        if (m.kind === 'directory') {
          if (livello < 8 && !/^(System Volume Information|\$|\.)/.test(nome) && !(nome === 'app' && /(^|\/)MILANAC$/.test(percorso))) {
            await dentro(m, p, livello + 1);
          }
        } else if (VIDEO.test(nome) && !nome.startsWith('._')) {
          const f = await m.getFile();
          if (!f.size) continue; // eslint-disable-line no-continue
          const d = new Date(f.lastModified);
          video.push({ percorso: p, byte: f.size, data: Dati.scriviData(d), maniglia: m });
        }
      }
    }
    await dentro(radiceScelta, '', 0);
    return video;
  }

  radice.Chiavetta = {
    leggi, modifiche, daSalvare, inAttesa: () => inAttesa.size, cambia, puoScrivere, cartella, salva, spiega, riconosci, leggiRosa, tieni, cercaVideo,
  };
})(window);
