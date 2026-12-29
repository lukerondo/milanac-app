/* MILANAC, gestionale delle partite: i dati.
   Funzioni senza pagina: leggono l'elenco della chiavetta, le analisi e la rosa, e li uniscono.
   Le usano la pagina (window.Dati), lo strumento che crea i resoconti e le prove (Node). */
(function (radice) {
  'use strict';

  const MESI = ['gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno', 'luglio', 'agosto',
    'settembre', 'ottobre', 'novembre', 'dicembre'];
  const MESI_BREVI = ['gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov', 'dic'];
  const GIORNI = ['domenica', 'lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato'];
  const GIORNI_BREVI = ['dom', 'lun', 'mar', 'mer', 'gio', 'ven', 'sab'];

  const TIPI = { campionato: 'Campionato', coppa: 'Coppa', amichevole: 'Amichevole', allenamento: 'Allenamento' };
  const SQUADRE = { milanac: 'MILANAC', futuro: 'MILANAC FUTURO' };
  const RUOLI = ['POR', 'DC', 'TD', 'TS', 'CDC', 'CC', 'COC', 'ED', 'ES', 'AD', 'AS', 'ATT'];
  const REPARTI = [
    { chiave: 'POR', nome: 'Portieri', ruoli: ['POR'] },
    { chiave: 'DIF', nome: 'Difensori', ruoli: ['DC', 'TD', 'TS'] },
    { chiave: 'CEN', nome: 'Centrocampisti', ruoli: ['CDC', 'CC', 'COC'] },
    { chiave: 'ATT', nome: 'Attaccanti', ruoli: ['ED', 'ES', 'AD', 'AS', 'ATT'] },
  ];
  /** Il compito assegnato dal capitano, e gli schemi: come sono stati rispettati. */
  const ESITI = { si: 'Rispettato', parte: 'In parte', no: 'Non rispettato' };
  const RIGHE_MASSIME = 5;
  const CARATTERI_MASSIMI = 420;

  // ---------------------------------------------------------------- date e numeri

  const due = (n) => String(n).padStart(2, '0');

  /** "2026-12-29T21:45" o "2026-12-29": un'ora locale, senza fuso. null se non è una data vera. */
  function leggiData(testo) {
    const m = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2}))?)?/.exec(testo || '');
    if (!m) return null;
    return dataVera(+m[1], +m[2], +m[3], +(m[4] || 0), +(m[5] || 0), +(m[6] || 0));
  }

  function dataVera(a, me, g, h, mi, s) {
    const d = new Date(a, me - 1, g, h, mi, s);
    const giusta = d.getFullYear() === a && d.getMonth() === me - 1 && d.getDate() === g
      && h < 24 && mi < 60 && s < 60;
    return giusta ? d : null;
  }

  /** La data scritta nel nome del file. La PS5 mette "EA SPORTS FC 27_20261229214530.mp4": l'ora della
      console, di solito quella in cui la registrazione è finita. */
  function dataDaNome(nome) {
    const base = nome.replace(/\.[^.]+$/, '');
    const ore = /(20\d{2})[-_. ]?(\d{2})[-_. ]?(\d{2})[-_. T]*(\d{2})[-_.:h ]?(\d{2})(?:[-_.:m ]?(\d{2}))?(?!\d)/g;
    let trovata = null;
    for (let m = ore.exec(base); m; m = ore.exec(base)) {
      trovata = dataVera(+m[1], +m[2], +m[3], +m[4], +m[5], +(m[6] || 0)) || trovata;
    }
    if (trovata) return trovata;
    const giorno = /(20\d{2})[-_. ]?(\d{2})[-_. ]?(\d{2})(?!\d)/.exec(base);
    return giorno ? dataVera(+giorno[1], +giorno[2], +giorno[3], 0, 0, 0) : null;
  }

  const scriviData = (d) => `${d.getFullYear()}-${due(d.getMonth() + 1)}-${due(d.getDate())}`
    + `T${due(d.getHours())}:${due(d.getMinutes())}`;
  const giornoBreve = (d) => `${GIORNI_BREVI[d.getDay()]} ${d.getDate()} ${MESI_BREVI[d.getMonth()]}`;
  const giornoLungo = (d) => `${GIORNI[d.getDay()]} ${d.getDate()} ${MESI[d.getMonth()]} ${d.getFullYear()}`;
  const ora = (d) => `${due(d.getHours())}:${due(d.getMinutes())}`;
  const haOra = (d) => d.getHours() + d.getMinutes() > 0;

  /** 754 → "12:34"; 3723 → "1:02:03". */
  function tempo(secondi) {
    const s = Math.max(0, Math.floor(secondi || 0));
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    return h ? `${h}:${due(m)}:${due(s % 60)}` : `${m}:${due(s % 60)}`;
  }

  /** "12:34", "1:02:03" o "754" → secondi; null se non si capisce. */
  function leggiTempo(testo) {
    const t = String(testo == null ? '' : testo).trim();
    if (!/^\d+(:\d{1,2}){0,2}$/.test(t)) return null;
    const parti = t.split(':').map(Number);
    if (parti.slice(1).some((n) => n > 59)) return null;
    return parti.reduce((somma, n) => somma * 60 + n, 0);
  }

  /** Il peso come lo mostra Windows (a multipli di 1024). */
  function peso(byte) {
    if (!(byte > 0)) return '';
    const gb = byte / 1024 ** 3;
    if (gb >= 1) return `${gb.toFixed(gb >= 10 ? 0 : 1).replace('.', ',')} GB`;
    const mb = byte / 1024 ** 2;
    return mb >= 1 ? `${Math.round(mb)} MB` : `${Math.max(1, Math.round(byte / 1024))} KB`;
  }

  const numero = (n, decimali) => n.toFixed(decimali).replace('.', ',');
  /** 7 → "7", 7.5 → "7,5", null → "s.v." (senza voto). */
  const voto = (n) => (n == null ? 's.v.' : numero(n, Number.isInteger(n) ? 0 : 1));
  /** Arrotondata a un decimale una volta sola, qui: così numero, colore e ordine vanno sempre d'accordo. */
  const media = (voti) => (voti.length ? Math.round((voti.reduce((a, b) => a + b, 0) * 10) / voti.length) / 10 : null);
  function fascia(n) {
    if (n == null) return 'sv';
    if (n < 5.5) return 'basso';
    if (n < 6) return 'quasi';
    return n < 7 ? 'sufficiente' : 'buono';
  }

  // ---------------------------------------------------------------- settimane e mesi

  /** Il lunedì della settimana di [d]. */
  function lunedi(d) {
    return new Date(d.getFullYear(), d.getMonth(), d.getDate() - ((d.getDay() + 6) % 7));
  }

  function titoloSettimana(inizio) {
    const fine = new Date(inizio.getFullYear(), inizio.getMonth(), inizio.getDate() + 6);
    return inizio.getMonth() === fine.getMonth()
      ? `${inizio.getDate()}-${fine.getDate()} ${MESI[fine.getMonth()]}`
      : `${inizio.getDate()} ${MESI_BREVI[inizio.getMonth()]} - ${fine.getDate()} ${MESI_BREVI[fine.getMonth()]}`;
  }

  /** Le voci (con .data) per mese e, dentro, per settimana da lunedì a domenica: prima le più recenti.
      Una settimana a cavallo di due mesi compare in tutti e due, ognuna con le sue partite. */
  function raggruppa(voci) {
    const mesi = [];
    for (const v of [...voci].sort((a, b) => b.data - a.data)) {
      const chiaveMese = `${v.data.getFullYear()}-${due(v.data.getMonth() + 1)}`;
      let mese = mesi[mesi.length - 1];
      if (!mese || mese.chiave !== chiaveMese) {
        const nome = MESI[v.data.getMonth()];
        mese = { chiave: chiaveMese, titolo: `${nome[0].toUpperCase()}${nome.slice(1)} ${v.data.getFullYear()}`, quante: 0, settimane: [] };
        mesi.push(mese);
      }
      const inizio = lunedi(v.data);
      const chiave = scriviData(inizio).slice(0, 10);
      let settimana = mese.settimane[mese.settimane.length - 1];
      if (!settimana || settimana.chiave !== chiave) {
        settimana = { chiave, titolo: titoloSettimana(inizio), voci: [] };
        mese.settimane.push(settimana);
      }
      settimana.voci.push(v);
      mese.quante += 1;
    }
    return mesi;
  }

  // ---------------------------------------------------------------- nomi

  const semplice = (testo) => String(testo || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .toLowerCase().replace(/[^a-z0-9]/g, '');
  const nomeFile = (percorso) => String(percorso || '').split(/[\\/]/).pop();
  const senzaEstensione = (nome) => nome.replace(/\.[^.]+$/, '');

  /** Il percorso di un file come indirizzo: ogni pezzo codificato, le barre no. Un percorso intero di
      Windows (E:\\...) diventa file:///E:/... */
  function indirizzo(percorso) {
    const pezzi = String(percorso).split(/[\\/]/);
    const disco = /^[A-Za-z]:$/.test(pezzi[0]) ? `file:///${pezzi.shift()}/` : '';
    return disco + pezzi.map((p) => (p === '..' || p === '.' ? p : encodeURIComponent(p))).join('/');
  }

  // ---------------------------------------------------------------- l'elenco scritto da "Apri MILANAC"

  /** "29/12/2026 21:45", "12/29/2026 09:45 PM" o "2026-12-29 21:45": come la scrive Windows su quel PC. */
  function dataDiWindows(testo) {
    const m = /(\d{1,4})[/.-](\d{1,2})[/.-](\d{1,4})\s+(\d{1,2})[:.](\d{2})(?:[:.]\d{2})?\s*([AP])?/i.exec(testo || '');
    if (!m) return null;
    const n = m.slice(1, 6).map(Number);
    const h = m[6] ? (n[3] % 12) + (/p/i.test(m[6]) ? 12 : 0) : n[3];
    if (m[1].length === 4) return dataVera(n[0], n[1], n[2], h, n[4], 0);
    // In America prima il mese: si riconosce da AM/PM o da un secondo numero oltre il 12.
    return m[6] || n[1] > 12 ? dataVera(n[2], n[0], n[1], h, n[4], 0) : dataVera(n[2], n[1], n[0], h, n[4], 0);
  }

  /** L'avvio mette i testi dentro al commento di una funzione, function(){/*...*\/}: così un nome di file
      con apici o altri segni non rompe lo script (Windows vieta * e / nei nomi). Qui il testo torna fuori. */
  function testoDi(f) {
    if (typeof f !== 'function') return String(f || '');
    const s = Function.prototype.toString.call(f);
    return s.slice(s.indexOf('/*') + 2, s.lastIndexOf('*/')).replace(/\uFEFF/g, '');
  }

  // I file del programma, il cestino di Windows e le briciole che lascia il Mac.
  const DA_SALTARE = /[\\/](MILANAC[\\/]app|\$RECYCLE\.BIN|System Volume Information)[\\/]|[\\/]\._[^\\/]*$/i;

  /** Il testo di Dati/elenco.js: righe "byte|data|percorso" sotto a un titolo con la chiocciola, e sotto a
      ogni resoconto le righe di dati trovate nel PDF. */
  function leggiCartella(testo) {
    const c = { radice: '', libero: 0, video: [], resoconti: [], tattiche: [], analisi: [], nuovi: [], regolamento: false };
    let dove = '';
    let pdf = null;
    for (const riga of String(testo || '').split(/\r?\n/)) {
      const titolo = /^@(\w+) ?(.*)$/.exec(riga);
      if (titolo) {
        [, dove] = titolo;
        if (dove === 'radice') c.radice = titolo[2].trim().replace(/[\\/]*$/, '\\');
        if (dove === 'regolamento') c.regolamento = true;
        if (dove === 'libero') c.libero = Number(titolo[2].replace(/\D/g, '')) || 0;
        continue;
      }
      if (dove === 'nuovi') { if (riga.trim()) c.nuovi.push(riga.trim()); continue; }
      if (riga.startsWith(SEGNO)) { if (pdf) pdf.righe.push(riga); continue; }
      const m = /^(\d*)\|([^|]*)\|(.+)$/.exec(riga);
      if (!m || !Array.isArray(c[dove])) continue;
      if (DA_SALTARE.test(m[3]) || m[1] === '0') continue;
      const dentro = c.radice && m[3].toLowerCase().startsWith(c.radice.toLowerCase());
      const quando = dataDiWindows(m[2]);
      const voce = {
        percorso: dentro ? `../${m[3].slice(c.radice.length).replace(/\\/g, '/')}` : m[3],
        byte: Number(m[1]) || 0, data: quando ? scriviData(quando) : null,
      };
      if (c[dove].some((v) => v.percorso.toLowerCase() === voce.percorso.toLowerCase())) continue;
      c[dove].push(voce);
      if (dove === 'resoconti') { pdf = { voce, righe: [] }; c.analisi.push(pdf); }
    }
    c.analisi = c.analisi.map(({ voce, righe }) => ({ pdf: voce.percorso, dati: datiNelPdf(righe.join('\n')) })).filter((a) => a.dati);
    return c;
  }

  // ---------------------------------------------------------------- i dati dentro ai PDF

  const SEGNO = '%MILANAC-DATI:';

  const byteInTesto = (byte) => new TextDecoder('utf-8').decode(byte);
  function daBase64(testo) {
    if (typeof atob === 'function') return byteInTesto(Uint8Array.from(atob(testo), (c) => c.charCodeAt(0)));
    return Buffer.from(testo, 'base64').toString('utf8');
  }

  const testuale = (x) => (typeof x === 'string' || typeof x === 'number' ? String(x) : '');
  const oggetti = (x) => (Array.isArray(x) ? x.filter((y) => y && typeof y === 'object') : []);
  const unoDi = (tabella, x) => (typeof x === 'string' && Object.keys(tabella).includes(x) ? x : null);
  const daUnoADieci = (n) => (typeof n === 'number' && n >= 1 && n <= 10 ? n : null);

  /** Un'analisi letta da un PDF, con ogni campo del tipo giusto: uno sbagliato non deve fermare tutta la pagina. */
  function aPosto(a) {
    const momenti = (x) => oggetti(x).filter((m) => Number.isFinite(m.t) && m.t >= 0)
      .map((m) => ({ ...m, testo: testuale(m.testo), video: Number.isInteger(m.video) && m.video > 0 ? m.video : 0 }));
    const r = a.risultato;
    const parole = {};
    for (const k of ['avversario', 'competizione', 'modulo', 'tattica', 'sintesi', 'limiti', 'creata']) parole[k] = testuale(a[k]);
    return {
      ...a, ...parole, id: testuale(a.id) || testuale(a.data), partita: unoDi(TIPI, a.partita), squadra: unoDi(SQUADRE, a.squadra),
      risultato: r && [r.noi, r.loro].every((n) => Number.isInteger(n) && n >= 0) ? { noi: r.noi, loro: r.loro } : null,
      video: oggetti(a.video).filter((v) => testuale(v.file)).map((v) => ({ file: testuale(v.file) })),
      schemi: oggetti(a.schemi).filter((s) => testuale(s.nome) && unoDi(ESITI, s.esito))
        .map((s) => ({ nome: testuale(s.nome), esito: s.esito, nota: testuale(s.nota), momenti: momenti(s.momenti) })),
      voti: oggetti(a.voti).filter((v) => testuale(v.nome)).map((v) => ({
        giocatore: testuale(v.giocatore), nome: testuale(v.nome), ruolo: testuale(v.ruolo), voto: daUnoADieci(v.voto), compito: unoDi(ESITI, v.compito),
        certezza: testuale(v.certezza), motivo: testuale(v.motivo), momenti: momenti(v.momenti),
        regole: (Array.isArray(v.regole) ? v.regole : [v.regole]).map(testuale).filter(Boolean), gioco: daUnoADieci(v.gioco),
      })),
    };
  }

  /** Le righe di dati (base64 di un JSON) → le analisi leggibili; quelle rovinate si saltano. */
  function leggiAnalisi(righe) {
    const buone = [];
    for (const r of righe || []) {
      try {
        const a = JSON.parse(daBase64(typeof r === 'string' ? r : r.dati));
        if (a && a.tipo === 'milanac-analisi' && leggiData(a.data)) {
          buone.push({ ...aPosto(a), pdf: typeof r === 'string' ? null : r.pdf });
        }
      } catch (e) { /* un PDF non nostro, o tagliato a metà */ }
    }
    return buone;
  }

  /** I dati di un'analisi in fondo al suo PDF: righe di commento "%MILANAC-DATI:2/5:…" (base64 a pezzi,
      perché il comando che le cerca su Windows non ama le righe lunghe). null se mancano o sono a metà. */
  function datiNelPdf(testo) {
    const pezzi = [];
    let quanti = 0;
    const cerca = new RegExp(`^${SEGNO}(\\d+)/(\\d+):([A-Za-z0-9+/=]+)`, 'gm');
    for (let m = cerca.exec(testo); m; m = cerca.exec(testo)) {
      if (+m[1] === 1) { pezzi.length = 0; quanti = +m[2]; }
      pezzi[+m[1] - 1] = m[3];
    }
    return quanti && pezzi.length === quanti && pezzi.every(Boolean) && Object.keys(pezzi).length === quanti ? pezzi.join('') : null;
  }

  /** L'analisi come righe da mettere in fondo al PDF. */
  function righePerPdf(analisi) {
    const testo = JSON.stringify(analisi);
    const base64 = typeof btoa === 'function' && typeof Buffer === 'undefined'
      ? btoa(String.fromCharCode(...new TextEncoder().encode(testo))) : Buffer.from(testo, 'utf8').toString('base64');
    const pezzi = base64.match(/.{1,3000}/g);
    return pezzi.map((p, i) => `${SEGNO}${i + 1}/${pezzi.length}:${p}`);
  }

  // ---------------------------------------------------------------- controllo di un'analisi

  /** Che cosa non va in un'analisi, in parole: elenco vuoto se è a posto. */
  function controlla(a) {
    const errori = [];
    const serve = (vero, testo) => { if (!vero) errori.push(testo); };
    serve(a.tipo === 'milanac-analisi', 'manca "tipo": "milanac-analisi"');
    serve(/^[\w-]{6,60}$/.test(a.id || ''), '"id" deve avere da 6 a 60 lettere, numeri o trattini');
    serve(leggiData(a.data), '"data" deve essere come 2026-12-29T21:45');
    serve(leggiData(a.creata), '"creata" deve essere come 2026-12-30T10:20');
    serve(TIPI[a.partita], `"partita" deve essere ${Object.keys(TIPI).join(', ')}`);
    serve(SQUADRE[a.squadra], '"squadra" deve essere milanac o futuro');
    if (a.partita !== 'allenamento') serve(a.avversario, 'manca "avversario"');
    if (a.risultato) serve([a.risultato.noi, a.risultato.loro].every((n) => Number.isInteger(n) && n >= 0), '"risultato" ha gol non validi');
    serve(Array.isArray(a.video) && a.video.length > 0 && a.video.every((v) => v.file), 'manca il nome del video');
    serve(a.sintesi, 'manca "sintesi"');
    serve(a.limiti, 'manca "limiti": che cosa non si vede dai fotogrammi');
    serve(Array.isArray(a.voti) && a.voti.length > 0, 'mancano i voti');
    const momenti = (chi, elenco) => (elenco || []).forEach((m) => {
      serve(Number.isFinite(m.t) && m.t >= 0 && m.testo, `${chi}: un momento non ha il tempo "t" in secondi o il testo`);
      serve(!m.video || (a.video || [])[m.video], `${chi}: un momento parla di un video che non c'è`);
    });
    const visti = new Set();
    for (const v of a.voti || []) {
      const chi = v.nome || v.giocatore || '?';
      serve(v.nome, 'un voto è senza nome');
      serve(!visti.has(semplice(v.giocatore || v.nome)), `${chi} ha due voti`);
      visti.add(semplice(v.giocatore || v.nome));
      serve(v.voto === null || (typeof v.voto === 'number' && v.voto >= 1 && v.voto <= 10 && Number.isInteger(v.voto * 2)),
        `${chi}: il voto va da 1 a 10, anche con il mezzo punto, oppure null per "senza voto"`);
      serve(RUOLI.includes(v.ruolo), `${chi}: ruolo sconosciuto (${v.ruolo})`);
      serve(v.gioco == null || (typeof v.gioco === 'number' && v.gioco >= 1 && v.gioco <= 10), `${chi}: "gioco" è il voto dato dal gioco, da 1 a 10`);
      serve(v.voto === null || ESITI[v.compito], `${chi}: "compito" deve essere si, parte o no`);
      serve(['alta', 'media', 'bassa'].includes(v.certezza), `${chi}: "certezza" deve essere alta, media o bassa`);
      serve(v.motivo && v.motivo.trim().length >= 40, `${chi}: manca il perché`);
      serve(!v.motivo || (v.motivo.length <= CARATTERI_MASSIMI && !/\n/.test(v.motivo)),
        `${chi}: il perché è lungo ${(v.motivo || '').length} caratteri, il massimo è ${CARATTERI_MASSIMI} (${RIGHE_MASSIME} righe)`);
      serve(v.regole == null || (Array.isArray(v.regole) && v.regole.every((r) => /^\d+$/.test(r))), `${chi}: "regole" è un elenco di numeri di articoli, come ["3"]`);
      momenti(chi, v.momenti);
      // Un voto senza un minuto che lo prova non si può controllare: quelli molto alti o molto bassi ne chiedono tre.
      const prove = Array.isArray(v.momenti) ? v.momenti.length : 0;
      const servono = v.voto === null ? 0 : v.voto > 7.5 || v.voto < 5 ? 3 : 1;
      serve(prove >= servono, `${chi}: per questo voto ${servono > 1 ? 'servono almeno tre momenti' : 'serve almeno un momento'} del filmato`);
      serve(v.voto === null || v.voto < 7 || v.compito === 'si', `${chi}: da 7 in su il compito deve essere rispettato ("si")`);
    }
    for (const s of a.schemi || []) {
      serve(s.nome && ESITI[s.esito], `schema "${s.nome || '?'}": servono nome ed esito (si, parte, no)`);
      momenti(`schema "${s.nome}"`, s.momenti);
    }
    return errori;
  }

  // ---------------------------------------------------------------- unione

  /** Di ogni analisi rifatta resta l'ultima (stesso id). */
  function ultime(analisi) {
    const perId = new Map();
    for (const a of analisi) {
      const prima = perId.get(a.id);
      if (!prima || String(a.creata || '') >= String(prima.creata || '')) perId.set(a.id, a);
    }
    return [...perId.values()];
  }

  /** I PDF da mostrare: di un resoconto rifatto solo l'ultimo. */
  function resocontiValidi(resoconti, analisi) {
    const buoni = new Set(ultime(analisi).map((a) => a.pdf));
    const vecchi = new Set(analisi.map((a) => a.pdf).filter((x) => x && !buoni.has(x)));
    return resoconti.filter((r) => !vecchi.has(r.indirizzo || r.percorso));
  }

  /** Le partite della chiavetta: quelle analizzate, con i loro video, e i video ancora da analizzare. */
  function partite({ video = [], analisi = [], modifiche = {} }) {
    const perNome = new Map();
    for (const v of video) {
      const nome = v.nome || nomeFile(v.percorso);
      const chiave = nome.toLowerCase();
      // Due copie dello stesso filmato: vale la più grande (l'altra può essere una copia a metà).
      if (!perNome.has(chiave) || perNome.get(chiave).byte < v.byte) perNome.set(chiave, { ...v, nome });
    }
    const usati = new Set();
    const voci = [];
    for (const a of ultime(analisi)) {
      const suoi = (a.video || []).map((r) => {
        const chiave = nomeFile(r.file).toLowerCase();
        const f = perNome.get(chiave);
        if (f) usati.add(chiave);
        return { nome: nomeFile(r.file), percorso: f ? f.percorso : null, byte: f ? f.byte : 0, maniglia: f && f.maniglia };
      });
      voci.push({
        id: `a-${a.id}`, analisi: a, data: leggiData(a.data), tipo: a.partita, squadra: a.squadra,
        avversario: a.avversario || '', risultato: a.risultato || null, competizione: a.competizione || '',
        video: suoi, pdf: a.pdf || null, esempio: !!a.esempio,
      });
    }
    for (const [chiave, v] of perNome) {
      if (usati.has(chiave)) continue;
      const m = (modifiche.video || {})[chiave] || {};
      const data = leggiData(m.data) || dataDaNome(v.nome) || leggiData(v.data);
      if (!data) continue;
      voci.push({
        id: `v-${chiave}`, analisi: null, data, tipo: TIPI[m.tipo] ? m.tipo : null,
        squadra: SQUADRE[m.squadra] ? m.squadra : null, avversario: m.avversario || '', risultato: m.risultato || null,
        competizione: m.competizione || '', video: [{ nome: v.nome, percorso: v.percorso, byte: v.byte, maniglia: v.maniglia }],
        pdf: null, esempio: !!v.esempio,
      });
    }
    return voci.sort((a, b) => b.data - a.data);
  }

  /** Il titolo di una partita: l'avversario, "Allenamento", o il giorno del video. */
  function titolo(p) {
    if (p.avversario) return p.avversario;
    if (p.tipo) return TIPI[p.tipo];
    return haOra(p.data) ? `Video delle ${ora(p.data)}` : 'Video';
  }

  /** V, N o P dal risultato (null senza risultato). */
  function esito(r) {
    if (!r) return null;
    return r.noi > r.loro ? 'V' : r.noi < r.loro ? 'P' : 'N';
  }

  /** I giocatori con i loro voti: la rosa, più chi ha preso un voto e nella rosa non c'è. */
  function giocatori(rosa, elencoPartite) {
    const tutti = (rosa || []).map((g) => ({ ...g, squadre: g.squadre || [], voti: [] }));
    const perId = new Map(tutti.map((g) => [g.id, g]));
    // Il nome conta solo se il voto non dice di chi è: prima il nome sulla carta, poi quello in gioco, e mai
    // tra due che si chiamano uguale. Un voto alla persona sbagliata è peggio di un voto in più tra i fuori rosa.
    const perNome = new Map();
    for (const campo of ['nome', 'gamertag']) {
      const questi = new Map();
      for (const g of tutti) {
        const n = semplice(g[campo]);
        if (n) questi.set(n, questi.has(n) ? null : g);
      }
      for (const [n, g] of questi) if (!perNome.has(n)) perNome.set(n, g);
    }
    for (const p of elencoPartite) {
      if (!p.analisi) continue;
      for (const v of p.analisi.voti) {
        const chiave = semplice(v.nome);
        let g = v.giocatore ? perId.get(v.giocatore) : perNome.get(chiave);
        if (!g) {
          g = { id: v.giocatore || `n-${chiave}`, nome: v.nome, ruolo: v.ruolo, squadre: [], voti: [], fuoriRosa: true };
          tutti.push(g);
          perId.set(g.id, g);
          if (!perNome.get(chiave)) perNome.set(chiave, g);
        }
        if (g.fuoriRosa && !g.squadre.includes(p.squadra)) g.squadre = [...g.squadre, p.squadra];
        g.voti.push({ ...v, partita: p, origine: v });
      }
    }
    for (const g of tutti) {
      g.voti.sort((a, b) => b.partita.data - a.partita.data);
      const numeri = g.voti.filter((v) => v.voto != null).map((v) => v.voto);
      g.media = media(numeri);
      g.partite = numeri.length;
      g.migliore = numeri.length ? Math.max(...numeri) : null;
      g.ultimo = numeri.length ? numeri[0] : null;
    }
    return tutti;
  }

  const postoRuolo = (r) => (RUOLI.includes(r) ? RUOLI.indexOf(r) : RUOLI.length);
  function ordina(elenco, come) {
    const nome = (a, b) => a.nome.localeCompare(b.nome, 'it');
    const modi = {
      ruolo: (a, b) => postoRuolo(a.ruolo) - postoRuolo(b.ruolo) || nome(a, b),
      media: (a, b) => (b.media == null ? -1 : b.media) - (a.media == null ? -1 : a.media) || nome(a, b),
      nome,
    };
    return [...elenco].sort(modi[come] || modi.ruolo);
  }

  // ---------------------------------------------------------------- regolamento

  /** Un testo semplice (blocco note) → articoli: una riga che comincia con # è un titolo, le righe
      vuote separano i paragrafi, **così** è grassetto. */
  function leggiRegolamento(testo) {
    const articoli = [];
    for (const riga of String(testo || '').replace(/^\uFEFF/, '').replace(/\r/g, '').split('\n')) {
      const t = /^#+\s*(.+)$/.exec(riga);
      if (t) articoli.push({ titolo: t[1].trim(), testo: '' });
      else if (articoli.length) articoli[articoli.length - 1].testo += `${riga}\n`;
      else if (riga.trim()) articoli.push({ titolo: 'Regolamento', testo: `${riga}\n` });
    }
    return articoli.map((a) => ({ titolo: a.titolo, testo: a.testo.trim() })).filter((a) => a.titolo || a.testo);
  }

  const Dati = {
    MESI, TIPI, SQUADRE, RUOLI, REPARTI, ESITI, RIGHE_MASSIME, CARATTERI_MASSIMI, SEGNO,
    leggiData, dataDaNome, scriviData, giornoBreve, giornoLungo, ora, haOra, tempo, leggiTempo, peso, numero, voto, media, fascia,
    lunedi, raggruppa, semplice, nomeFile, senzaEstensione, indirizzo, dataDiWindows, testoDi, leggiCartella, leggiAnalisi, datiNelPdf,
    righePerPdf, controlla, resocontiValidi,
    partite, titolo, esito, giocatori, ordina, leggiRegolamento,
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = Dati;
  else radice.Dati = Dati;
})(typeof window === 'undefined' ? globalThis : window);
