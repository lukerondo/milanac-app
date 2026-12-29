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
  /** Quelle della chiavetta e quelle fatte su questo PC: per ogni video vale l'ultima. */
  function modifiche() {
    const qui = nellaMemoria().video || {};
    const la = sullaChiavetta.video || {};
    const video = {};
    for (const k of new Set([...Object.keys(la), ...Object.keys(qui)])) video[k] = recente(qui[k], la[k]);
    return { video };
  }

  /** Quante modifiche ci sono solo su questo PC. */
  function daSalvare() {
    const qui = nellaMemoria().video || {};
    const la = sullaChiavetta.video || {};
    return Object.keys(qui).filter((k) => !la[k] || String(qui[k].quando) > String(la[k].quando)).length;
  }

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

  /** Porta nella cartella le modifiche fatte su questo PC, una scrittura alla volta. Falso se l'utente non
      ha dato il permesso. */
  let ultima = Promise.resolve();
  function salva(chiedi) {
    ultima = ultima.catch(() => {}).then(() => scriviModifiche(chiedi));
    return ultima;
  }
  async function scriviModifiche(chiedi) {
    const dir = await cartella(chiedi);
    if (!dir) return false;
    const tutte = modifiche();
    // L'avvio lo mette nel commento di uno script: un asterisco potrebbe chiuderlo.
    const testo = JSON.stringify(tutte, null, 1).replace(/\*/g, '\\u002a');
    await scrivi(dir, 'Dati', 'modifiche.json', testo);
    sullaChiavetta = tutte;
    return true;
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

  /** Prova a tenere il file sulla chiavetta: vero se ci è riuscita. */
  async function tieni(file, dove) {
    const dir = await cartella(true);
    if (!dir) return false;
    await scrivi(dir, dove.cartella, dove.nome || file.name, file);
    return true;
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
    leggi, modifiche, daSalvare, cambia, puoScrivere, cartella, salva, riconosci, leggiRosa, tieni, cercaVideo,
  };
})(window);
