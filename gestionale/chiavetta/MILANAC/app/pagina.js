/* MILANAC, gestionale delle partite: la pagina.
   A sinistra partite, resoconti e tattiche; al centro la rosa con le carte e i voti; a destra il
   regolamento. L'indirizzo dopo # dice che cosa si sta guardando, così il tasto Indietro funziona. */
(function () {
  'use strict';
  const { Dati, Chiavetta, Pacchetto } = window;
  const $ = (id) => document.getElementById(id);

  // Con il browser già aperto la finestra nasce a metà schermo e le colonne ai lati spariscono: si allarga.
  if (matchMedia('(display-mode: standalone)').matches && innerWidth <= 1020 && screen.availWidth > 1100) {
    moveTo(screen.availLeft || 0, screen.availTop || 0);
    resizeTo(screen.availWidth, screen.availHeight);
  }

  // ---------------------------------------------------------------- attrezzi

  /** Un elemento con attributi, ascoltatori (onclick...) e figli. I testi entrano sempre come testo. */
  function el(nome, attributi, ...figli) {
    const e = document.createElement(nome);
    for (const [k, v] of Object.entries(attributi || {})) {
      if (v == null || v === false) continue;
      if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
      else if (k === 'style') for (const [p, x] of Object.entries(v)) e.style.setProperty(p, x);
      else e.setAttribute(k, v === true ? '' : v);
    }
    e.append(...figli.flat(Infinity).filter((f) => f != null && f !== false));
    return e;
  }

  const DISEGNI = {
    guarda: '<path d="M7 4.5v15l12-7.5z" fill="currentColor" stroke="none"/>',
    pdf: '<path d="M6 3h8l4 4v14H6zM14 3v4h4M9 13h6M9 17h4"/>',
    cerca: '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>',
    indietro: '<path d="m14.5 5-7 7 7 7"/>',
    si: '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
    parte: '<path d="M5 12h14"/>',
    no: '<path d="m6.5 6.5 11 11m0-11-11 11"/>',
    pacchetto: '<path d="M4 7h16v13H4zM4 7l3-4h10l3 4M10 11h4"/>',
    regola: '<path d="M5 4h11a3 3 0 0 1 3 3v13H8a3 3 0 0 1-3-3zM5 17a3 3 0 0 1 3-3h11M9 8h6"/>',
  };
  function icona(nome) {
    const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    s.setAttribute('viewBox', '0 0 24 24');
    s.setAttribute('class', 'icona');
    s.setAttribute('aria-hidden', 'true');
    s.innerHTML = DISEGNI[nome];
    return s;
  }

  const plurale = (n, uno, molti) => `${n} ${n === 1 ? uno : molti}`;
  const indirizzo = (p) => (/^blob:/.test(p) ? p : Dati.indirizzo(p));

  /** Con [fai] ha un tasto e resta finché non si preme o si chiude. */
  function avviso(testo, tipo, tasto, fai) {
    const a = el('div', { class: `avviso ${tipo || ''}` }, el('p', {}, testo),
      fai && el('button', { type: 'button', class: 'tasto', onclick: () => { a.remove(); fai(); } }, tasto),
      el('button', { type: 'button', class: 'chiudi', 'aria-label': 'Chiudi', onclick: () => a.remove() }, icona('no')));
    $('avvisi').append(a);
    if (tipo !== 'errore' && !fai) setTimeout(() => a.remove(), 9000);
    return a;
  }

  const copia = async (testo) => {
    try { await navigator.clipboard.writeText(testo); return true; } catch (e) { /* si prova a mano */ }
    const t = el('textarea', { class: 'fuori-vista' });
    t.value = testo;
    document.body.append(t);
    t.select();
    let fatto = false;
    try { fatto = document.execCommand('copy'); } catch (e) { /* niente */ }
    t.remove();
    return fatto;
  };

  // ---------------------------------------------------------------- dati

  // Li scrive "Apri MILANAC" nella cartella Dati, un file per cosa: se uno è rovinato gli altri si leggono.
  const elenco = Dati.leggiCartella(Dati.testoDi(window.MILANAC_CARTELLA));
  Chiavetta.leggi(Dati.testoDi(window.MILANAC_MODIFICHE));
  const veri = {
    video: elenco.video, resoconti: elenco.resoconti, tattiche: elenco.tattiche,
    analisi: Dati.leggiAnalisi(elenco.analisi), rosa: Chiavetta.leggiRosa(Dati.testoDi(window.MILANAC_ROSA)),
  };
  const finti = window.MILANAC_ESEMPIO || { video: [], resoconti: [], tattiche: [], analisi: [], rosa: null };
  const suo = Dati.leggiRegolamento(Dati.testoDi(window.MILANAC_REGOLAMENTO_SUO));
  let articoli = suo.length ? suo : window.MILANAC_REGOLAMENTO || [];

  const vista = (() => {
    const base = { squadra: 'tutte', ordine: 'ruolo', regole: true };
    try { return { ...base, ...JSON.parse(localStorage.getItem('milanac.vista')) }; } catch (e) { return base; }
  })();
  const ricorda = () => { try { localStorage.setItem('milanac.vista', JSON.stringify(vista)); } catch (e) { /* pazienza */ } };

  const stato = { scheda: 'partite', tipo: 'tutti', soloDa: false, cerca: '', reparto: 'tutti', tipoVoti: 'tutti', esempio: null, destra: 'regole', cercaRegole: '' };

  /** Finché sulla chiavetta non c'è niente si guarda un esempio, dichiarato come tale. */
  const vuota = () => !['video', 'analisi', 'resoconti', 'tattiche'].some((k) => veri[k].length) && !veri.rosa;
  const demo = () => (stato.esempio == null ? vuota() : stato.esempio);

  let tutte = []; // le partite di tutte e due le squadre
  let partite = []; // quelle della squadra scelta in alto
  let giocatori = [];
  const dellaSquadra = (p) => vista.squadra === 'tutte' || !p.squadra || p.squadra === vista.squadra;
  function calcola() {
    const f = demo() ? finti : veri;
    tutte = Dati.partite({ video: f.video, analisi: f.analisi, modifiche: demo() ? {} : Chiavetta.modifiche() });
    partite = tutte.filter(dellaSquadra);
    giocatori = Dati.giocatori(f.rosa && f.rosa.giocatori, partite)
      .filter((g) => vista.squadra === 'tutte' || !g.squadre.length || g.squadre.includes(vista.squadra) || g.voti.length);
  }

  // ---------------------------------------------------------------- pezzi comuni

  const nomeEsito = { V: 'Vinta', N: 'Pareggiata', P: 'Persa' };
  const classeEsito = { V: 'vinta', N: 'pari', P: 'persa' };
  const punteggio = (r) => (r ? `${r.noi}-${r.loro}` : '');

  function segno(p) {
    const e = Dati.esito(p.risultato);
    if (e) return el('span', { class: `esito ${classeEsito[e]}`, title: nomeEsito[e] }, e, el('span', { class: 'solo-voce' }, `, ${nomeEsito[e]}`));
    return el('span', { class: 'esito video' }, icona('guarda'));
  }

  const quando = (p) => `${Dati.giornoBreve(p.data)}${Dati.haOra(p.data) ? `, ${Dati.ora(p.data)}` : ''}`;
  /** Sotto al titolo nell'elenco: il giorno, il tipo, e la squadra quando è il Futuro. */
  const sottotitolo = (p) => [Dati.giornoBreve(p.data), p.avversario && p.tipo ? Dati.TIPI[p.tipo] : null,
    vista.squadra === 'tutte' && p.squadra === 'futuro' ? 'Futuro' : null].filter(Boolean).join(' · ');
  const nomePartita = (p) => (p.avversario
    ? `${Dati.SQUADRE[p.squadra] || 'MILANAC'} ${punteggio(p.risultato) || '-'} ${p.avversario}` : Dati.titolo(p));

  const votoTondo = (n, grande) => el('span', { class: `voto ${Dati.fascia(n)}${grande ? ' grande' : ''}` },
    Dati.voto(n), el('span', { class: 'solo-voce' }, n == null ? ', senza voto' : ' su 10'));

  function compito(v) {
    if (!Dati.ESITI[v.compito]) return null;
    return el('span', { class: `compito ${v.compito}` }, icona(v.compito), `Compito ${Dati.ESITI[v.compito].toLowerCase()}`);
  }

  /** Sotto al perché: il compito, il voto che ha dato il gioco, gli articoli citati. */
  const note = (v, ...altro) => el('div', { class: 'note' }, compito(v), v.certezza === 'bassa' && el('span', { class: 'certezza' }, 'Visto in pochi episodi'),
    v.gioco != null && el('span', { class: 'certezza' }, `Per il gioco ${Dati.numero(v.gioco, 1)}`), regoleCitate(v), ...altro);

  function momenti(elencoMomenti, p, vai) {
    if (!elencoMomenti || !elencoMomenti.length) return null;
    return el('ul', { class: 'momenti' }, elencoMomenti.map((m) => {
      const dove = `#partita/${encodeURIComponent(p.id)}@${m.t}.${m.video || 0}`;
      return el('li', {}, el('a', {
        href: dove,
        onclick: vai && ((e) => { e.preventDefault(); vai(m.t, m.video || 0); }),
      }, icona('guarda'), el('b', {}, Dati.tempo(m.t)), ` ${m.testo}`));
    }));
  }

  function regoleCitate(v) {
    if (!v.regole || !v.regole.length) return null;
    // I numeri sono quelli del regolamento dell'app: in uno scritto da lui lo stesso articolo può averne un altro.
    const soloTitolo = (x) => Dati.semplice(x.titolo.replace(/^\d+\.\s*/, ''));
    return v.regole.map((r) => {
      const citato = (window.MILANAC_REGOLAMENTO || []).find((x) => x.titolo.startsWith(`${r}.`));
      const a = citato && articoli.find((x) => soloTitolo(x) === soloTitolo(citato));
      return a && el('button', { type: 'button', class: 'citata', onclick: () => apriRegola(a) }, icona('regola'), a.titolo);
    });
  }

  const testata = (titolo, sotto, ...altro) => el('header', { class: 'testa-centro' },
    el('div', {}, el('h1', {}, titolo), sotto && el('p', { class: 'sotto' }, sotto)), ...altro);
  const torna = (dove, testo) => el('a', { class: 'torna', href: dove }, icona('indietro'), testo);

  function scelte(nome, voci, attuale, cambia) {
    return el('div', { class: 'scelte', role: 'group', 'aria-label': nome }, voci.map(([k, testo, quanti]) => el('button', {
      type: 'button', 'aria-pressed': String(k === attuale), onclick: () => cambia(k),
    }, testo, quanti != null && el('span', { class: 'quanti' }, String(quanti)))));
  }

  // ---------------------------------------------------------------- la carta del giocatore, come nell'app

  const PELLI = {
    vuota: ['#f5f1e6', '#7c7c84', '#b4b4bc'],
    bronzo: ['#1d0f03', '#6b3e1d', '#fbe2c6'],
    argento: ['#1b2024', '#6f7981', '#ffffff'],
    oro: ['#2a1f06', '#876419', '#fff6cf'],
    rossonera: ['#f6d77f', '#d9b65a', '#8c6f2a'],
    nero_oro: ['#ebcb73', '#d9b65a', '#8c6f2a'],
    blu: ['#ffffff', '#e7c76b', '#6fcbff'],
  };
  function pelle(g) {
    if (g.speciale === 'neroOro') return 'nero_oro';
    if (g.speciale === 'blu') return 'blu';
    if (g.overall == null) return 'vuota';
    if (g.overall < 65) return 'bronzo';
    if (g.overall < 75) return 'argento';
    return g.overall < 85 ? 'oro' : 'rossonera';
  }
  const FORMA = 'M16,0 L84,0 Q85,9 100,10 L100,89 Q100,94 90,95.5 L56,99 Q50,100 44,99 L10,95.5 Q0,94 0,89 L0,10 Q15,9 16,0 Z';

  function carta(g) {
    const nome = pelle(g);
    const [testo, bordo, filo] = PELLI[nome];
    const bonus = g.speciale ? g.bonus || 0 : 0;
    const su = (n) => (n == null ? null : Math.min(99, n + bonus));
    const numeri = Object.entries(g.statistiche || {}).slice(0, 6);
    const contorno = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    contorno.setAttribute('viewBox', '0 0 100 100');
    contorno.setAttribute('preserveAspectRatio', 'none');
    contorno.setAttribute('class', 'carta-bordo');
    contorno.setAttribute('aria-hidden', 'true');
    contorno.innerHTML = `<path d="${FORMA}" vector-effect="non-scaling-stroke" class="b1"/>`
      + `<path d="${FORMA}" transform="translate(3 2.1) scale(.94 .958)" vector-effect="non-scaling-stroke" class="b2"/>`;
    const foto = g.foto && /^data:image\/(png|jpe?g|webp);base64,/.test(g.foto);
    const omino = { class: 'carta-figura omino', src: 'app/immagini/carte/omino.webp', alt: '' };
    return el('span', { class: 'carta', 'aria-hidden': 'true', style: { '--testo': testo, '--bordo': bordo, '--filo': filo } },
      el('span', { class: 'carta-dentro' },
        el('img', { class: 'carta-fondo', src: `app/immagini/carte/${nome}_fondo.webp`, alt: '' }),
        foto ? el('img', { class: `carta-figura ${g.ritaglio ? 'ritaglio' : 'intera'}`, src: g.foto, alt: '', onerror: (e) => e.target.replaceWith(el('img', omino)) }) : el('img', omino),
        el('img', { class: 'carta-targa', src: `app/immagini/carte/${nome}_targa.webp`, alt: '' })),
      contorno,
      el('span', { class: 'carta-testa' },
        el('b', {}, g.overall == null ? '??' : String(su(g.overall))),
        bonus > 0 && g.overall != null && el('i', {}, `+${bonus}`),
        el('span', {}, g.ruolo || '-')),
      el('span', { class: 'carta-nome', style: { '--lungo': String(Math.max(9, g.nome.length)) } }, g.nome),
      el('span', { class: 'carta-numeri' }, numeri.length
        ? numeri.map(([k, v]) => el('span', {}, el('small', {}, k), el('b', {}, String(su(v)))))
        : el('span', { class: 'carta-motto' }, g.archetipo || (g.squadre || []).map((s) => (s === 'futuro' ? 'Futuro' : 'Milanac')).join(' · ') || 'Milanac')),
      el('img', { class: 'carta-stemma', src: 'app/immagini/stemma.png', alt: '' }));
  }

  // ---------------------------------------------------------------- testata

  function disegnaTestata() {
    $('squadre').replaceChildren(...[['tutte', 'Tutte'], ['milanac', 'MILANAC'], ['futuro', 'FUTURO']].map(([k, t]) => el('button', {
      type: 'button', 'aria-pressed': String(vista.squadra === k),
      onclick: () => { vista.squadra = k; ricorda(); disegna(); },
    }, t)));
    const byte = veri.video.reduce((s, v) => s + v.byte, 0);
    $('chiavetta').textContent = demo() || !veri.video.length ? ''
      : `${plurale(veri.video.length, 'video', 'video')}, ${Dati.peso(byte)}${elenco.libero ? `. Liberi ${Dati.peso(elenco.libero)}` : ''}`;
    const n = demo() ? 0 : Chiavetta.daSalvare();
    $('salva').hidden = !(n && Chiavetta.puoScrivere());
    $('salva').textContent = n === Chiavetta.inAttesa() ? `Salva ${n} file` : `Salva ${plurale(n, 'modifica', 'modifiche')}`;
    $('mostra-regole').setAttribute('aria-pressed', String(vista.regole));
    $('colonne').classList.toggle('senza-regole', !vista.regole);
  }

  // ---------------------------------------------------------------- a sinistra

  function disegnaSinistra() {
    const f = demo() ? finti : veri;
    const resoconti = Dati.resocontiValidi(f.resoconti, f.analisi).filter((r) => { const p = partitaDi(r); return !p || dellaSquadra(p); });
    const prima = $('elenco');
    const quante = { partite: partite.length, resoconti: resoconti.length, tattiche: f.tattiche.length };
    const linguette = el('div', { class: 'linguette', role: 'tablist', 'aria-label': 'Che cosa elencare' },
      [['partite', 'Partite'], ['resoconti', 'Resoconti'], ['tattiche', 'Tattiche']].map(([k, t]) => el('button', {
        type: 'button', role: 'tab', 'aria-selected': String(stato.scheda === k), 'aria-controls': 'elenco',
        onclick: () => { stato.scheda = k; disegnaSinistra(); },
      }, t, el('span', { class: 'quanti' }, String(quante[k])))));
    const testa = el('div', { class: 'testa-colonna' }, linguette);
    const lista = el('div', { class: 'elenco', id: 'elenco', role: 'tabpanel', 'data-scheda': stato.scheda });
    if (stato.scheda === 'partite') {
      const cerca = el('input', {
        type: 'search', placeholder: 'Cerca avversario o mese', 'aria-label': 'Cerca una partita', value: stato.cerca,
        oninput: (e) => { stato.cerca = e.target.value; elencaPartite(lista); },
      });
      testa.append(el('label', { class: 'cerca' }, icona('cerca'), cerca), filtriPartite() || '');
      elencaPartite(lista);
    } else elencaDocumenti(lista, stato.scheda === 'resoconti' ? resoconti : f.tattiche, stato.scheda);
    const alto = prima && prima.dataset.scheda === stato.scheda ? prima.scrollTop : 0;
    $('sinistra').replaceChildren(testa, lista);
    lista.scrollTop = alto;
    segnaCorrente();
  }

  /** La partita di un resoconto; niente se è un PDF senza i voti dentro. */
  const partitaDi = (d) => tutte.find((p) => p.pdf && p.pdf === (d.indirizzo || d.percorso));

  function filtriPartite() {
    const da = partite.filter((p) => !p.analisi).length;
    const tipi = Object.entries(Dati.TIPI).filter(([k]) => partite.some((p) => p.tipo === k));
    if (stato.tipo !== 'tutti' && !tipi.some(([k]) => k === stato.tipo)) stato.tipo = 'tutti';
    if (!da) stato.soloDa = false;
    if (!da && tipi.length < 2) return null;
    return el('div', { class: 'filtri' },
      tipi.length > 1 && el('select', { 'aria-label': 'Tipo di partita', onchange: (e) => { stato.tipo = e.target.value; elencaPartite($('elenco')); } },
        [['tutti', 'Tutte'], ...tipi].map(([k, t]) => el('option', { value: k, selected: k === stato.tipo }, t))),
      da > 0 && el('div', { class: 'scelte' }, el('button', { type: 'button', 'aria-pressed': String(stato.soloDa), onclick: () => { stato.soloDa = !stato.soloDa; disegnaSinistra(); } },
        'Da analizzare', el('span', { class: 'quanti' }, String(da)))));
  }

  const parole = (p) => Dati.semplice([Dati.titolo(p), Dati.giornoLungo(p.data), quando(p), Dati.TIPI[p.tipo], Dati.SQUADRE[p.squadra], p.competizione].join(' '));

  function elencaPartite(dove) {
    const cercate = stato.cerca.trim().split(/\s+/).map(Dati.semplice).filter(Boolean);
    const scelteOra = partite.filter((p) => (stato.tipo === 'tutti' || p.tipo === stato.tipo) && !(stato.soloDa && p.analisi)
      && cercate.every((c) => parole(p).includes(c)));
    if (!scelteOra.length) {
      dove.replaceChildren(partite.length ? el('p', { class: 'niente' }, 'Nessuna partita con questi filtri.') : invitoVideo());
      return;
    }
    dove.replaceChildren(...Dati.raggruppa(scelteOra).map((m) => el('section', { class: 'mese' },
      el('h2', {}, m.titolo, el('span', { class: 'quanti' }, String(m.quante))),
      m.settimane.map((s) => el('div', { class: 'settimana' },
        el('h3', {}, `Settimana ${s.titolo}`),
        el('ul', {}, s.voci.map((p) => el('li', {}, el('a', { class: 'riga', href: `#partita/${encodeURIComponent(p.id)}`, 'data-id': p.id },
          segno(p),
          el('span', { class: 'riga-testo' }, el('b', {}, Dati.titolo(p)), el('small', {}, sottotitolo(p)),
            !p.analisi && el('small', { class: 'attesa' }, 'Da analizzare')),
          el('span', { class: 'riga-fine' }, p.risultato && el('b', {}, punteggio(p.risultato)),
            !p.analisi && !p.risultato && el('small', {}, Dati.peso(p.video[0].byte))))))))))));
    segnaCorrente();
  }

  function invitoVideo() {
    return el('div', { class: 'niente' },
      el('p', {}, 'Qui compaiono i video registrati con la PS5, divisi per mese e per settimana.'),
      el('p', {}, 'Copiali sulla chiavetta, o nella cartella MILANAC, dentro Video. Poi riapri il gestionale con ', el('b', {}, 'Apri MILANAC'), '.'),
      Chiavetta.puoScrivere() && el('button', { type: 'button', class: 'tasto', onclick: cercaVideo }, 'Cerca i video adesso'));
  }

  function elencaDocumenti(dove, documenti, quali) {
    if (!documenti.length) {
      dove.replaceChildren(el('p', { class: 'niente' }, quali === 'resoconti'
        ? 'Qui compaiono i resoconti in PDF che prepara Claude. Quelli nei Download li prendo da solo quando apri il gestionale; gli altri trascinali in questa finestra.'
        : 'Qui compaiono le tattiche del capitano in PDF. Mettile nella cartella Tattiche, o trascinale in questa finestra.'));
      return;
    }
    const conData = documenti.map((d) => {
      const nome = Dati.nomeFile(d.percorso);
      return { ...d, nome, data: Dati.dataDaNome(nome) || Dati.leggiData(d.data) || new Date(0) };
    });
    const riga = (d) => {
      // Un resoconto si chiama come la sua partita; un PDF qualunque col nome del file.
      const p = partitaDi(d);
      return el('li', {}, el('a', { class: 'riga', href: indirizzo(d.indirizzo || d.percorso), target: '_blank', rel: 'noopener' },
        el('span', { class: 'esito video' }, icona('pdf')),
        el('span', { class: 'riga-testo' },
          el('b', {}, p ? Dati.titolo(p) : Dati.senzaEstensione(d.nome)),
          el('small', {}, [Dati.giornoBreve(d.data), p && p.avversario ? Dati.TIPI[p.tipo] : Dati.peso(d.byte)].filter(Boolean).join(' · ')),
          quali === 'resoconti' && !p && el('small', { class: 'attesa' }, 'Dentro non ci sono i voti')),
        el('span', { class: 'riga-fine' }, p && p.risultato && el('b', {}, punteggio(p.risultato)))));
    };
    dove.replaceChildren(...Dati.raggruppa(conData).map((m) => el('section', { class: 'mese' },
      el('h2', {}, m.titolo, el('span', { class: 'quanti' }, String(m.quante))),
      el('ul', {}, m.settimane.flatMap((x) => x.voci).map(riga)))));
  }

  function segnaCorrente() {
    const ora = rotta();
    for (const a of document.querySelectorAll('#elenco a[data-id]')) {
      if (ora.cosa === 'partita' && a.dataset.id === ora.id) a.setAttribute('aria-current', 'page');
      else a.removeAttribute('aria-current');
    }
  }

  // ---------------------------------------------------------------- al centro: la rosa

  function rosa() {
    const conVoto = giocatori.filter((g) => g.partite).length;
    const analizzate = partite.filter((p) => p.analisi).length;
    if (!giocatori.length) {
      return [testata('La rosa', 'Qui ci saranno i giocatori con le loro carte.'), el('div', { class: 'invito' },
        el('h2', {}, 'Porta qui la rosa dall\'app'),
        el('ol', {}, el('li', {}, 'Apri l\'app MILANAC sul PC, dal sito, ed entra con un account del Direttivo.'),
          el('li', {}, 'Nella Sala Direttivo apri Rosa e squadre, poi i tre puntini in alto a destra: ', el('b', {}, 'Scarica la rosa per il gestionale'), '.'),
          el('li', {}, 'Riapri il gestionale: prende il file da solo dalla cartella Download.')),
        el('p', {}, 'Dentro ci sono nomi, nomi in gioco, ruoli, carte e foto. Il file resta qui: nel pacchetto per l\'analisi vanno solo nomi, ruoli e numeri di maglia, mai le foto.'),
        el('div', { class: 'tasti' },
          el('button', { type: 'button', class: 'tasto pieno', onclick: () => $('scegli-file').click() }, 'Scegli il file della rosa'),
          el('button', { type: 'button', class: 'tasto', onclick: () => { stato.esempio = true; disegna(); } }, 'Guarda un esempio')))];
    }
    const reparti = [['tutti', 'Tutti', null], ...Dati.REPARTI.filter((r) => giocatori.some((g) => r.ruoli.includes(g.ruolo))).map((r) => [r.chiave, r.nome, null])];
    const scelti = Dati.ordina(giocatori.filter((g) => stato.reparto === 'tutti'
      || Dati.REPARTI.find((r) => r.chiave === stato.reparto).ruoli.includes(g.ruolo)), vista.ordine);
    const griglia = (chi) => el('ul', { class: 'griglia' }, chi.map((g) => el('li', {}, tessera(g))));
    const gruppi = vista.ordine !== 'ruolo' || stato.reparto !== 'tutti' ? [griglia(scelti)]
      : [...Dati.REPARTI, { nome: 'Senza ruolo', ruoli: [] }].map((r) => {
        const chi = scelti.filter((g) => (r.ruoli.length ? r.ruoli.includes(g.ruolo) : !Dati.RUOLI.includes(g.ruolo)));
        return chi.length ? el('section', { class: 'reparto' }, el('h2', {}, r.nome), griglia(chi)) : null;
      });
    return [testata('La rosa', `${plurale(giocatori.length, 'giocatore', 'giocatori')}. ${conVoto
      ? `${plurale(analizzate, 'partita analizzata', 'partite analizzate')}: tocca una carta per leggere i voti.` : 'I voti compaiono dopo la prima partita analizzata.'}`),
    el('div', { class: 'barra' }, scelte('Reparto', reparti, stato.reparto, (k) => { stato.reparto = k; disegnaCentro(); }),
      el('label', { class: 'ordine' }, 'Ordina per ', el('select', { onchange: (e) => { vista.ordine = e.target.value; ricorda(); disegnaCentro(); } },
        [['ruolo', 'Ruolo'], ['media', 'Media voto'], ['nome', 'Nome']].map(([k, t]) => el('option', { value: k, selected: vista.ordine === k }, t))))),
    ...gruppi.filter(Boolean)];
  }

  function tessera(g) {
    const descrizione = [g.nome, g.ruolo, g.overall && `overall ${Math.min(99, g.overall + (g.speciale ? g.bonus || 0 : 0))}`,
      g.partite ? `media ${Dati.numero(g.media, 1)} in ${plurale(g.partite, 'partita', 'partite')}` : 'ancora senza voti'].filter(Boolean).join(', ');
    return el('a', { class: 'tessera', href: `#giocatore/${encodeURIComponent(g.id)}`, 'aria-label': descrizione }, carta(g),
      el('span', { class: 'tessera-voto', 'aria-hidden': 'true' }, g.partite
        ? [el('span', { class: `voto ${Dati.fascia(g.media)}` }, Dati.numero(g.media, 1)), el('small', {}, plurale(g.partite, 'partita', 'partite'))]
        : el('small', {}, 'Senza voti')));
  }

  // ---------------------------------------------------------------- al centro: un giocatore

  function schedaGiocatore(id) {
    const g = giocatori.find((x) => x.id === id);
    if (!g) return [torna('#rosa', 'La rosa'), testata('Giocatore non trovato', 'Forse è cambiato il filtro della squadra, o la rosa è stata aggiornata.')];
    const tipi = [...new Set(g.voti.map((v) => v.partita.tipo))].filter(Boolean);
    if (!tipi.includes(stato.tipoVoti)) stato.tipoVoti = 'tutti';
    const voti = g.voti.filter((v) => stato.tipoVoti === 'tutti' || v.partita.tipo === stato.tipoVoti);
    const numeri = voti.filter((v) => v.voto != null);
    const m = Dati.media(numeri.map((v) => v.voto));
    const rispettati = voti.filter((v) => v.compito === 'si').length;
    const conCompito = voti.filter((v) => Dati.ESITI[v.compito]).length;
    const dato = (nome, ...valore) => el('div', {}, el('dt', {}, nome), el('dd', {}, ...valore));
    const maglia = [g.ruolo, g.numero != null && `numero ${g.numero}`, (g.squadre || []).map((s) => Dati.SQUADRE[s]).join(' e ')].filter(Boolean).join(' · ');
    return [torna('#rosa', 'La rosa'),
      el('header', { class: 'profilo' }, carta(g), el('div', { class: 'profilo-testo' },
        el('h1', {}, g.nome), el('p', { class: 'sotto' }, maglia),
        g.gamertag && el('p', { class: 'sotto' }, `In gioco: ${g.gamertag}`),
        numeri.length ? el('dl', { class: 'dati' }, dato('Media voto', votoTondo(m, true)),
          dato('Partite con voto', String(numeri.length)),
          dato('Voto più alto', Dati.voto(Math.max(...numeri.map((v) => v.voto)))),
          conCompito > 0 && dato('Compito rispettato', `${rispettati} su ${conCompito}`))
          : el('p', { class: 'niente' }, 'Ancora nessun voto: arrivano con la prima partita analizzata.'))),
      tipi.length > 1 && scelte('Tipo di partita', [['tutti', 'Tutte'], ...tipi.map((t) => [t, Dati.TIPI[t]])], stato.tipoVoti, (k) => { stato.tipoVoti = k; disegnaCentro(); }),
      numeri.length > 1 && andamento([...numeri].reverse()),
      el('ol', { class: 'voti' }, voti.map((v) => el('li', { class: 'giudizio' }, votoTondo(v.voto, true), el('div', {},
        el('h2', {}, el('a', { href: `#partita/${encodeURIComponent(v.partita.id)}` }, nomePartita(v.partita))),
        el('p', { class: 'sotto' }, [quando(v.partita), Dati.TIPI[v.partita.tipo], v.ruolo && `giocava ${v.ruolo}`].filter(Boolean).join(' · ')),
        el('p', { class: 'motivo' }, v.motivo),
        note(v, v.partita.pdf && el('a', { href: indirizzo(v.partita.pdf), target: '_blank', rel: 'noopener' }, icona('pdf'), 'Resoconto')),
        momenti(v.momenti, v.partita)))))];
  }

  /** L'andamento dei voti: una linea sola, la sufficienza tratteggiata, i valori anche nell'elenco sotto. */
  function andamento(voti) {
    const ns = 'http://www.w3.org/2000/svg';
    const figura = el('figure', { class: 'andamento' }, el('figcaption', {}, 'Andamento dei voti'));
    const suggerimento = el('div', { class: 'suggerimento', hidden: true });
    const svg = document.createElementNS(ns, 'svg');
    const nodo = (nome, attributi, testo) => {
      const n = document.createElementNS(ns, nome);
      for (const [k, v] of Object.entries(attributi)) n.setAttribute(k, v);
      if (testo != null) n.textContent = testo;
      return n;
    };
    function traccia() {
      const largo = Math.max(280, figura.clientWidth - 32);
      const alto = 150;
      const m = { su: 14, giu: 26, sin: 26, des: 40 };
      const x = (i) => m.sin + (voti.length === 1 ? 0 : (i * (largo - m.sin - m.des)) / (voti.length - 1));
      const y = (v) => m.su + ((10 - v) * (alto - m.su - m.giu)) / 9;
      svg.setAttribute('viewBox', `0 0 ${largo} ${alto}`);
      svg.setAttribute('width', largo);
      svg.setAttribute('height', alto);
      svg.setAttribute('role', 'group');
      svg.setAttribute('aria-label', `Andamento dei voti in ${voti.length} partite, dalla più vecchia alla più recente`);
      svg.replaceChildren();
      for (const t of [2, 4, 8, 10]) {
        svg.append(nodo('line', { x1: m.sin, x2: largo - m.des, y1: y(t), y2: y(t), class: 'filo' }), nodo('text', { x: m.sin - 8, y: y(t) + 4, class: 'asse', 'text-anchor': 'end' }, t));
      }
      svg.append(nodo('line', { x1: m.sin, x2: largo - m.des, y1: y(6), y2: y(6), class: 'soglia' }), nodo('text', { x: m.sin - 8, y: y(6) + 4, class: 'asse', 'text-anchor': 'end' }, 6),
        // Il nome della soglia sta dove la linea dei voti non passa.
        voti[0].voto >= 6 ? nodo('text', { x: m.sin + 4, y: y(6) + 15, class: 'asse' }, 'Sufficienza')
          : nodo('text', { x: m.sin + 4, y: y(6) - 6, class: 'asse' }, 'Sufficienza'));
      svg.append(nodo('path', { d: voti.map((v, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)},${y(v.voto).toFixed(1)}`).join(' '), class: 'linea' }));
      const mostra = (i) => {
        const v = voti[i];
        suggerimento.replaceChildren(el('b', {}, Dati.voto(v.voto)), el('span', {}, `${Dati.titolo(v.partita)}, ${Dati.giornoBreve(v.partita.data)}`));
        suggerimento.hidden = false;
        suggerimento.style.left = `${Math.min(largo - 90, Math.max(90, x(i) + 16))}px`;
        suggerimento.style.top = `${y(v.voto) + 14}px`;
      };
      const passo = voti.length > 1 ? x(1) - x(0) : 40;
      voti.forEach((v, i) => {
        const p = nodo('a', { href: `#partita/${encodeURIComponent(v.partita.id)}`, class: 'punto', 'aria-label': `${Dati.voto(v.voto)} con ${Dati.titolo(v.partita)}, ${Dati.giornoBreve(v.partita.data)}` });
        // La zona da toccare è larga quanto lo spazio tra due voti, senza uscire dal grafico.
        const da = Math.max(0, x(i) - Math.max(12, passo / 2));
        const a = Math.min(largo, x(i) + Math.max(12, passo / 2));
        p.append(nodo('rect', { x: da, y: 0, width: a - da, height: alto - m.giu + 6, fill: 'transparent' }),
          nodo('circle', { cx: x(i), cy: y(v.voto), r: 5 }));
        p.addEventListener('pointerenter', () => mostra(i));
        p.addEventListener('focus', () => mostra(i));
        p.addEventListener('pointerleave', () => { suggerimento.hidden = true; });
        p.addEventListener('blur', () => { suggerimento.hidden = true; });
        svg.append(p);
      });
      const u = voti.length - 1;
      svg.append(nodo('text', { x: x(u) + 12, y: y(voti[u].voto) + 5, class: 'ultimo' }, Dati.voto(voti[u].voto)));
      const giorni = voti.length <= Math.floor(largo / 90) ? voti.map((_, i) => i) : [0, u];
      for (const i of giorni) {
        const d = voti[i].partita.data;
        svg.append(nodo('text', { x: x(i), y: alto - 6, class: 'asse', 'text-anchor': i === 0 ? 'start' : 'middle' }, `${d.getDate()} ${Dati.MESI[d.getMonth()].slice(0, 3)}`));
      }
    }
    figura.append(svg, suggerimento);
    let largoPrima = 0;
    new ResizeObserver(() => {
      if (figura.clientWidth && figura.clientWidth !== largoPrima) { largoPrima = figura.clientWidth; traccia(); }
    }).observe(figura);
    return figura;
  }

  // ---------------------------------------------------------------- al centro: una partita

  /** Il lettore: uno o più filmati della partita, con i salti e la moviola. */
  function lettore(p) {
    const video = el('video', { controls: true, preload: 'metadata', playsinline: true });
    const problema = el('div', { class: 'problema', hidden: true });
    let quale = -1;
    let url = null;
    let voluto = null;
    const libera = () => { if (url) URL.revokeObjectURL(url); url = null; };
    function guasto(...testo) {
      problema.replaceChildren(...testo);
      problema.hidden = false;
      video.hidden = true;
    }
    async function apri(i) {
      if (i === quale) return;
      quale = i;
      libera();
      problema.hidden = true;
      video.hidden = false;
      const v = p.video[i];
      for (const b of scelteVideo.querySelectorAll('button')) b.setAttribute('aria-pressed', String(+b.dataset.i === i));
      if (!v || (!v.percorso && !v.maniglia)) {
        guasto(el('p', {}, el('b', {}, 'Non trovo il filmato. '), 'Forse è stato tolto dalla chiavetta: i voti e il resoconto restano qui.'), v && el('p', { class: 'sotto' }, `Cercavo ${v.nome}`));
        return;
      }
      if (v.maniglia) { url = URL.createObjectURL(await v.maniglia.getFile()); video.src = url; } else video.src = indirizzo(v.percorso);
    }
    video.addEventListener('error', () => guasto(
      el('p', {}, el('b', {}, 'Questo filmato qui non si apre. '), 'Può essere stato spostato, copiato a metà, o registrato in un formato che il browser non legge.'),
      el('p', {}, 'Per i prossimi scegli il formato MP4: in ', el('a', { href: '#guida' }, 'Come si usa'), ' c\'è scritto dove. Per guardarlo adesso aprilo da Esplora file.'),
      el('p', { class: 'sotto' }, p.video[quale].percorso)));
    video.addEventListener('loadedmetadata', () => { if (voluto != null) { video.currentTime = voluto; voluto = null; } });
    function vai(t, i, senzaPartire) {
      const stesso = (i || 0) === quale;
      if (!stesso) { voluto = t; apri(i || 0); } else if (video.readyState >= 1) video.currentTime = t; else voluto = t;
      if (!senzaPartire) video.play().catch(() => {});
      video.scrollIntoView({ block: 'nearest' });
    }
    const salta = (s) => () => { video.currentTime = Math.max(0, video.currentTime + s); };
    const scelteVideo = el('div', { class: 'scelte' }, p.video.length > 1 && p.video.map((v, i) => el('button', {
      type: 'button', 'data-i': String(i), 'aria-pressed': 'false', onclick: () => apri(i),
    }, `Video ${i + 1}`)));
    const velocita = el('select', { 'aria-label': 'Velocità', onchange: (e) => { video.playbackRate = +e.target.value; } },
      [['0.25', 'Moviola'], ['0.5', 'Rallentato'], ['1', 'Normale'], ['2', 'Doppia'], ['4', 'Quadrupla']].map(([k, t]) => el('option', { value: k, selected: k === '1' }, t)));
    const pezzo = el('div', { class: 'lettore' }, video, problema, el('div', { class: 'barra' }, p.video.length > 1 && scelteVideo,
      el('button', { type: 'button', class: 'tasto', onclick: salta(-10) }, 'Indietro 10 s'),
      el('button', { type: 'button', class: 'tasto', onclick: salta(10) }, 'Avanti 10 s'),
      el('label', { class: 'ordine' }, 'Velocità ', velocita)));
    pezzo.chiudi = () => { video.pause(); video.removeAttribute('src'); video.load(); libera(); };
    apri(0);
    // impegno: 'lavoro' mentre si prepara un pacchetto, 'pronto' finché non è stato salvato. rivedi: i dati sono cambiati.
    return { pezzo, vai, video, attuale: () => p.video[quale], impegno: null, rivedi: () => {}, smetti: () => {} };
  }

  let aperto = null;
  const impegno = () => aperto && aperto.impegno;
  /** Prima di lasciare la pagina di una partita col pacchetto a metà, o pronto ma non salvato. */
  const siLascia = () => !impegno() || window.confirm(impegno() === 'lavoro'
    ? 'Sto ancora preparando il pacchetto: se cambi pagina si ferma.\n\nCambio lo stesso?'
    : 'Il pacchetto è pronto ma non l\'hai ancora salvato: se cambi pagina lo perdi.\n\nCambio lo stesso?');

  function paginaPartita(id, t, quale) {
    const p = tutte.find((x) => x.id === id);
    if (!p) return [torna('#rosa', 'La rosa'), testata('Partita non trovata', 'Forse il video ora fa parte di un resoconto: cercala nell\'elenco a sinistra.')];
    const l = lettore(p);
    aperto = l;
    if (t != null) l.vai(t, quale, true);
    const a = p.analisi;
    const intesta = (x) => testata(nomePartita(x), [Dati.giornoLungo(x.data) + (Dati.haOra(x.data) ? `, ${Dati.ora(x.data)}` : ''), Dati.TIPI[x.tipo], x.competizione,
      a && a.modulo && `modulo ${a.modulo}`].filter(Boolean).join(' · '),
    x.pdf && el('a', { class: 'tasto pieno', href: indirizzo(x.pdf), target: '_blank', rel: 'noopener' }, icona('pdf'), 'Resoconto in PDF'));
    let testa = intesta(p);
    if (!a) {
      const dati = modulo(p, (nuova) => {
        const t2 = intesta(nuova);
        testa.replaceWith(t2);
        testa = t2;
        titoloFinestra();
        l.rivedi();
      });
      return [torna('#rosa', 'La rosa'), testa, l.pezzo, dati, preparazione(p, l)];
    }
    const perRuolo = [...a.voti].sort((x, y) => Dati.RUOLI.indexOf(x.ruolo) - Dati.RUOLI.indexOf(y.ruolo));
    const chi = (v) => giocatori.find((g) => g.voti.some((x) => x.origine === v));
    const squadra = Dati.media(a.voti.filter((v) => v.voto != null).map((v) => v.voto));
    return [torna('#rosa', 'La rosa'), testa, l.pezzo,
      el('section', { class: 'blocco' }, el('h2', {}, 'In breve'), el('p', { class: 'motivo' }, a.sintesi),
        a.tattica && el('p', { class: 'sotto' }, `Confrontata con la tattica "${a.tattica}".`)),
      a.schemi && a.schemi.length > 0 && el('section', { class: 'blocco' }, el('h2', {}, 'Schemi e strategie'), el('ul', { class: 'schemi' }, a.schemi.map((s) => el('li', {},
        el('span', { class: `compito ${s.esito}` }, icona(s.esito), Dati.ESITI[s.esito]),
        el('div', {}, el('h3', {}, s.nome), s.nota && el('p', {}, s.nota), momenti(s.momenti, p, l.vai)))))),
      el('section', { class: 'blocco' }, el('h2', {}, 'I voti', squadra != null && el('small', {}, `media squadra ${Dati.numero(squadra, 1)}`)),
        el('ol', { class: 'voti' }, perRuolo.map((v) => {
          const g = chi(v);
          return el('li', { class: 'giudizio' }, votoTondo(v.voto, true), el('div', {},
            el('h3', {}, g ? el('a', { href: `#giocatore/${encodeURIComponent(g.id)}` }, v.nome) : v.nome, el('small', {}, v.ruolo)),
            el('p', { class: 'motivo' }, v.motivo),
            note(v),
            momenti(v.momenti, p, l.vai)));
        }))),
      a.limiti && el('section', { class: 'blocco' }, el('h2', {}, 'Che cosa non si vede'), el('p', { class: 'motivo' }, a.limiti)),
      !p.esempio && p.video.some((v) => v.percorso || v.maniglia) && el('details', { class: 'blocco' }, el('summary', {}, 'Rifare l\'analisi'), preparazione(p, l))];
  }

  /** La partita com'è adesso: dopo una modifica i dati sono quelli nuovi. */
  const adesso = (p) => tutte.find((x) => x.id === p.id) || p;

  // ---------------------------------------------------------------- i dati di una partita ancora da analizzare

  /** Si salvano da soli mentre si scrive. [cambiata] riceve la partita con i dati nuovi. */
  function modulo(p, cambiata) {
    const chiave = p.video[0].nome;
    const campo = (nome, controllo, aiuto) => el('label', { class: 'campo' }, el('span', {}, nome), controllo, aiuto && el('small', {}, aiuto));
    const scelta = (nome, voci, attuale) => el('select', { name: nome }, [['', 'Da scegliere'], ...voci].map(([k, t]) => el('option', { value: k, selected: k === (attuale || '') }, t)));
    const gol = (nome, valore) => el('input', { type: 'number', name: nome, min: '0', max: '99', inputmode: 'numeric', value: valore == null ? '' : String(valore), 'aria-label': nome === 'noi' ? 'Gol nostri' : 'Gol loro' });
    const esito = el('p', { class: 'sotto', role: 'status' }, p.esempio ? 'In questo esempio i dati non si possono cambiare.' : 'Si salvano da soli mentre scrivi.');
    let attesa = 0;
    function salva() {
      const d = new FormData(f);
      const n = (k) => (d.get(k) === '' ? null : Math.max(0, Math.min(99, Math.round(+d.get(k)))));
      const noi = n('noi');
      const loro = n('loro');
      const fatto = Chiavetta.cambia(chiave, {
        tipo: d.get('tipo') || null, squadra: d.get('squadra') || null, avversario: d.get('avversario').trim(), competizione: d.get('competizione').trim(),
        risultato: noi == null || loro == null ? null : { noi, loro }, data: d.get('quando') || null,
      });
      esito.textContent = !fatto ? 'Il browser non riesce a salvare i dati: restano finché questa finestra è aperta.'
        : (noi == null) !== (loro == null) ? 'Per il risultato scrivi tutti e due i numeri.' : 'Salvato.';
    }
    /** L'elenco e il titolo si rifanno un attimo dopo: chi scrive e poi clicca trova tutto al suo posto. */
    async function mostra() {
      calcola();
      disegnaTestata();
      disegnaSinistra();
      cambiata(adesso(p));
      // Se il permesso di scrivere c'è già, le modifiche vanno subito nella cartella.
      try { if (await Chiavetta.salva(false)) disegnaTestata(); } catch (e) { /* resta il tasto in alto */ }
    }
    const f = el('form', {
      class: 'blocco modulo',
      onsubmit: (e) => e.preventDefault(),
      oninput: () => { salva(); clearTimeout(attesa); attesa = setTimeout(mostra, 400); },
    },
    el('h2', {}, 'I dati della partita'),
    el('p', { class: 'sotto' }, 'Servono a ritrovarla nell\'elenco e finiscono nel pacchetto per l\'analisi. Dopo l\'analisi arrivano dal resoconto.'),
    el('fieldset', { class: 'campi', disabled: p.esempio },
      campo('Che cos\'è', scelta('tipo', Object.entries(Dati.TIPI), p.tipo)),
      campo('Squadra', scelta('squadra', Object.entries(Dati.SQUADRE), p.squadra)),
      campo('Avversario', el('input', { type: 'text', name: 'avversario', value: p.avversario, maxlength: '40', autocomplete: 'off' })),
      el('div', { class: 'campo' }, el('span', {}, 'Risultato'), el('div', { class: 'gol' }, gol('noi', p.risultato && p.risultato.noi), '-', gol('loro', p.risultato && p.risultato.loro)), el('small', {}, 'Prima i nostri gol')),
      campo('Competizione', el('input', { type: 'text', name: 'competizione', value: p.competizione, maxlength: '60', autocomplete: 'off' })),
      campo('Giorno e ora', el('input', { type: 'datetime-local', name: 'quando', value: Dati.scriviData(p.data) }))),
    esito);
    return f;
  }

  // ---------------------------------------------------------------- il pacchetto per l'analisi

  const inFila = (parole) => parole.join(', ').replace(/, ([^,]*)$/, ' e $1');
  /** Il percorso di un filmato come lo vuole la finestra di Windows; niente se non si sa dov'è la cartella. */
  const percorsoWindows = (v) => (/^\.\.\//.test(v.percorso || '') ? elenco.radice && elenco.radice + v.percorso.slice(3).replace(/\//g, '\\') : v.percorso);

  function preparazione(p, l) {
    if (p.esempio) return null;
    // "16" vuol dire 16 minuti: si riscrive 16:00, così si vede.
    const minuti = (campo) => { if (/^\s*\d+\s*$/.test(campo.value)) campo.value = `${campo.value.trim()}:00`; return campo.value.trim(); };
    const da = el('input', { type: 'text', inputmode: 'numeric', value: '0:00', 'aria-label': 'Dal minuto', class: 'tempo', onchange: (e) => minuti(e.target) });
    const a = el('input', { type: 'text', inputmode: 'numeric', value: '', placeholder: 'fine', 'aria-label': 'Al minuto', class: 'tempo', onchange: (e) => minuti(e.target) });
    const qui = (campo) => () => { campo.value = Dati.tempo(l.video.currentTime); };
    const passo = el('select', { 'aria-label': 'Un\'immagine ogni' }, [['1', '1 secondo'], ['2', '2 secondi'], ['3', '3 secondi'], ['5', '5 secondi']].map(([k, t]) => el('option', { value: k, selected: k === '2' }, t)));
    const nitidezza = el('select', { 'aria-label': 'Nitidezza' }, [['1280', 'Normale'], ['1920', 'Alta, file più pesanti']].map(([k, t]) => el('option', { value: k }, t)));
    const file = el('input', { type: 'file', accept: 'video/*,.mkv', hidden: true, onchange: () => { if (file.files[0]) parti(file.files[0]); } });
    const esito = el('div', { class: 'pacchetto-esito', role: 'status' });
    const avvia = el('button', { type: 'button', class: 'tasto pieno', onclick: chiediFile }, icona('pacchetto'), 'Prepara il pacchetto');
    const dentro = el('p', { class: 'dentro' });
    const nomi = () => ((veri.rosa && veri.rosa.giocatori) || []).map((g) => ({ id: g.id, nome: g.nome, gamertag: g.gamertag || null, ruolo: g.ruolo || null, numero: g.numero == null ? null : g.numero, squadre: g.squadre || [] }));
    let ferma = false;
    let indirizzi = [];
    const libera = () => { indirizzi.forEach((u) => URL.revokeObjectURL(u)); indirizzi = []; };
    // Il pacchetto già pronto: le immagini restano, i dati della partita si rimettono ogni volta che cambiano.
    let rimetti = () => {};
    l.smetti = () => { ferma = true; rimetti = () => {}; libera(); };
    l.rivedi = () => { aggiorna(); rimetti(); };

    /** Che cosa fare adesso. Un pacchetto pronto e non salvato resta lì sotto finché non ne parte un altro. */
    const aiuto = el('div');
    const aiuta = (...pezzi) => { aiuto.replaceChildren(...pezzi); if (l.impegno) esito.prepend(aiuto); else esito.replaceChildren(aiuto); };

    /** Che cosa finirà nel pacchetto, e che cosa manca. */
    function aggiorna() {
      const q = adesso(p);
      const manca = [!q.squadra && 'la squadra', !q.tipo && 'il tipo di partita', !q.avversario && q.tipo !== 'allenamento' && 'l\'avversario'].filter(Boolean);
      const quanti = nomi().length;
      dentro.replaceChildren(...[
        manca.length ? el('b', {}, `Qui sopra ${manca.length > 1 ? 'mancano' : 'manca'} ${inFila(manca)}: ${manca.length > 1 ? 'servono' : 'serve'} per l'analisi. `)
          : `Nel pacchetto: le immagini${q.avversario ? `, ${nomePartita(q)}` : ''}${quanti ? ` e i nomi di ${plurale(quanti, 'giocatore', 'giocatori')}` : ''}. `,
        !quanti && el('b', {}, 'Manca la rosa: in Come si usa c\'è scritto come scaricarla dall\'app.')].filter(Boolean));
    }

    /** I dati della partita come sono adesso, compresi quelli scritti un attimo fa o mentre si aspettava. */
    function scheda() {
      calcola();
      const q = adesso(p);
      return {
        // Rifacendo un'analisi l'id resta quello: con un altro la partita comparirebbe due volte.
        id: q.analisi ? q.analisi.id : Dati.scriviData(q.data).replace('T', '-').replace(':', ''),
        partita: { data: Dati.scriviData(q.data), partita: q.tipo, squadra: q.squadra, avversario: q.avversario, risultato: q.risultato, competizione: q.competizione },
        rosa: nomi(),
      };
    }

    async function chiediFile() {
      const v = l.attuale();
      if (v && v.maniglia) { parti(await v.maniglia.getFile()); return; }
      const dove = v && percorsoWindows(v);
      const copiato = dove && (await copia(dove));
      aiuta(el('p', {}, copiato ? 'Nella finestra premi Ctrl+V, poi Invio: il percorso del filmato è già copiato.' : 'Nella finestra scegli lo stesso filmato:'),
        el('p', { class: 'sotto lungo' }, dove || (v ? v.nome : '')));
      file.click();
    }

    async function parti(scelto, comunque) {
      const inizio = Dati.leggiTempo(minuti(da) || '0');
      const fine = minuti(a) ? Dati.leggiTempo(a.value) : 0;
      file.value = '';
      if (inizio == null || fine == null || (fine && fine <= inizio)) { avviso('Controlla i minuti di inizio e fine: per esempio 1:30 e 16:45.', 'errore'); return; }
      const v = l.attuale();
      // Lo stesso filmato con un altro nome si riconosce dal peso.
      if (v && !comunque && scelto.name.toLowerCase() !== v.nome.toLowerCase() && scelto.size !== v.byte) {
        aiuta(el('p', {}, el('b', {}, 'Non è il filmato di questa partita. ')),
          el('p', { class: 'lungo' }, `Hai scelto ${scelto.name}. Questa partita è ${v.nome}.`),
          el('div', { class: 'tasti' }, el('button', { type: 'button', class: 'tasto', onclick: chiediFile }, 'Scegli di nuovo'),
            el('button', { type: 'button', class: 'tasto', onclick: () => parti(scelto, true) }, 'Usa quello che ho scelto')));
        return;
      }
      l.video.pause();
      ferma = false;
      rimetti = () => {};
      libera();
      l.impegno = 'lavoro';
      avvia.disabled = true;
      const barra = el('progress', { max: '1', value: '0', 'aria-label': 'Avanzamento' });
      const parole2 = el('p', {}, 'Apro il filmato.');
      esito.replaceChildren(barra, parole2, el('button', { type: 'button', class: 'tasto', onclick: () => { ferma = true; } }, 'Ferma'));
      let fatto = null;
      try {
        fatto = await Pacchetto.prepara({
          file: scelto, nome: v && v.nome, da: inizio, a: fine, passo: +passo.value, larghezza: +nitidezza.value, fermo: () => ferma,
          avanza: (s) => {
            barra.value = s.fatti / s.totale;
            parole2.textContent = `Immagini: ${s.fatti} su ${s.totale}, ${Dati.peso(s.byte)}.${s.fatti > 5 ? ` Mancano circa ${s.mancano < 60 ? plurale(Math.ceil(s.mancano), 'secondo', 'secondi') : plurale(Math.round(s.mancano / 60), 'minuto', 'minuti')}.` : ''} Lascia aperta questa finestra.`;
          },
        });
        if (!fatto) esito.replaceChildren(el('p', {}, 'Fermato: non è stato creato nessun file.'));
      } catch (e) {
        esito.replaceChildren(el('p', { class: 'male' }, e.message === 'illeggibile'
          ? 'Il browser non riesce a leggere questo filmato. Per i prossimi scegli il formato MP4: in Come si usa c\'è scritto dove.'
          : 'Il filmato si è fermato mentre lo leggevo. Se è sulla chiavetta, controlla che sia inserita bene e riprova; se succede ancora, copialo sul PC.'));
      }
      avvia.disabled = false;
      l.impegno = null;
      if (fatto) pronto(fatto, scelto);
    }

    function pronto({ quante, chiudi }, scelto) {
      const frase = el('blockquote');
      const copiato = el('button', { type: 'button', class: 'tasto', onclick: async () => { copiato.textContent = (await copia(frase.textContent)) ? 'Copiato' : 'Copia non riuscita: seleziona il testo'; } });
      const cambiati = el('p', { class: 'cambiati', hidden: true }, `I dati della partita sono cambiati: salva di nuovo ${quante > 1 ? 'tutte le parti' : 'il pacchetto'} e manda ${quante > 1 ? 'quelle' : 'quello'} con scritto "corretto".`);
      const daSalvare = new Set();
      const tasti = Array.from({ length: quante }, (_, i) => el('a', {
        class: 'tasto',
        onclick: (e) => {
          rimetti();
          daSalvare.delete(i);
          if (!daSalvare.size) { l.impegno = null; cambiati.hidden = true; }
          e.currentTarget.classList.add('salvato');
        },
      }));
      let dentroOra = '';
      let correzioni = 0;
      rimetti = () => {
        const dati = scheda();
        if (JSON.stringify(dati) === dentroOra) return;
        // Tra i Download c'è già quello di prima: il nuovo ha un altro nome, per non mandare quello vecchio.
        if (dentroOra && daSalvare.size < quante) { correzioni += 1; cambiati.hidden = false; }
        dentroOra = JSON.stringify(dati);
        l.impegno = 'pronto';
        libera();
        const zip = chiudi(dati);
        indirizzi = zip.map((b) => URL.createObjectURL(b));
        const q = dati.partita;
        tasti.forEach((t, i) => {
          t.href = indirizzi[i];
          t.download = `MILANAC analisi ${q.data.replace('T', ' ').replace(':', '.')}${correzioni ? ` corretto${correzioni > 1 ? ` ${correzioni}` : ''}` : ''}${quante > 1 ? ` (${i + 1} di ${quante})` : ''}.zip`;
          t.textContent = `${quante > 1 ? `Parte ${i + 1}` : 'Il pacchetto'}, ${Dati.peso(zip[i].size)}`;
          t.classList.remove('salvato');
          daSalvare.add(i);
        });
        frase.textContent = `Ti allego il pacchetto di ${q.avversario ? `${Dati.SQUADRE[q.squadra] || 'MILANAC'} - ${q.avversario}` : 'una nostra partita'} di ${Dati.giornoLungo(Dati.leggiData(q.data))}`
          + ` (${plurale(quante, 'file zip', 'file zip')}) e la tattica del capitano in PDF. Analizza la partita con il metodo analisi-partita del progetto e preparami il resoconto con i voti.`;
        copiato.textContent = 'Copia il messaggio';
      };
      rimetti();
      esito.replaceChildren(
        el('h3', {}, quante > 1 ? `Pronto, in ${quante} file` : 'Pronto'),
        el('ol', { class: 'passi' },
          el('li', {}, 'Salva sul PC ', el('div', { class: 'tasti' }, tasti), cambiati),
          el('li', {}, 'Nella conversazione con Claude dove lavori all\'app MILANAC allega ', quante > 1 ? 'tutte le parti' : 'il pacchetto', ' e la tattica del capitano in PDF, poi manda questo messaggio:',
            frase, copiato),
          el('li', {}, 'Quando arriva il resoconto in PDF scaricalo e riapri il gestionale: lo trova da solo nei Download.')),
        el('p', { class: 'sotto' }, `Ricavato da ${scelto.name}. Il filmato originale non è cambiato.`));
    }

    const sezione = el('section', { class: 'blocco pacchetto' }, el('h2', {}, 'Prepara l\'analisi'),
      el('p', {}, 'Un filmato intero in chat non passa. Qui ne ricavi le immagini, una ogni pochi secondi, in un pacchetto leggero da allegare.'),
      el('div', { class: 'riga-campi' },
        el('span', {}, 'Dal minuto ', da, el('button', { type: 'button', class: 'piccolo', onclick: qui(da) }, 'usa questo punto')),
        el('span', {}, 'al minuto ', a, el('button', { type: 'button', class: 'piccolo', onclick: qui(a) }, 'usa questo punto')),
        el('label', {}, 'Un\'immagine ogni ', passo), el('label', {}, 'Nitidezza ', nitidezza)),
      el('p', { class: 'sotto' }, 'Tieni dentro la lobby con i nomi e i ruoli, all\'inizio, e le prestazioni dei compagni, alla fine. Taglia il resto.'),
      avvia, dentro, file, esito);
    aggiorna();
    return sezione;
  }

  // ---------------------------------------------------------------- come si usa

  function guida() {
    const passo = (titolo, ...testo) => el('li', {}, el('h2', {}, titolo), ...testo.map((t) => el('p', {}, t)));
    return [torna('#rosa', 'La rosa'), testata('Come si usa', 'Dalla PS5 ai voti. I primi due passi si fanno una volta sola.'),
      el('ol', { class: 'guida' }, window.MILANAC_GUIDA ? window.MILANAC_GUIDA.map((g) => passo(g.titolo, ...g.testo)) : null),
      el('div', { class: 'tasti' }, el('button', { type: 'button', class: 'tasto', onclick: () => { stato.esempio = !demo(); location.hash = '#rosa'; disegna(); } }, demo() ? 'Torna ai tuoi dati' : 'Guarda l\'esempio'),
        Chiavetta.puoScrivere() && el('button', { type: 'button', class: 'tasto', onclick: cercaVideo }, 'Cerca i video a mano')),
      el('p', { class: 'sotto versione' }, `Versione: ${window.MILANAC_VERSIONE}`)];
  }

  // ---------------------------------------------------------------- a destra

  const SCALA = [
    ['9 - 10', 'Partita perfetta o quasi: compito rispettato sempre e giocate che la decidono.'],
    ['8', 'Molto sopra la media: compito rispettato, pochissimi errori, incide spesso.'],
    ['7', 'Buona prova: rispetta le consegne e aggiunge qualcosa.'],
    ['6', 'Sufficiente: fa quello che gli è chiesto, senza errori pesanti.'],
    ['5', 'Insufficiente: esce spesso dalla posizione, o sbaglia le scelte che la tattica chiede.'],
    ['4', 'Gravemente insufficiente: compito ignorato, o errori che costano gol.'],
    ['1 - 3', 'Solo per chi abbandona il ruolo o gioca contro la squadra.'],
    ['s.v.', 'Senza voto: si è visto troppo poco per giudicare.'],
  ];

  function disegnaDestra(daAprire) {
    const linguette = el('div', { class: 'linguette', role: 'tablist', 'aria-label': 'Regole e voti' }, [['regole', 'Regolamento'], ['scala', 'Scala dei voti']].map(([k, t]) => el('button', {
      type: 'button', role: 'tab', 'aria-selected': String(stato.destra === k), 'aria-controls': 'regole', onclick: () => { stato.destra = k; disegnaDestra(); },
    }, t)));
    const testa = el('div', { class: 'testa-colonna' }, linguette);
    const corpo = el('div', { class: 'regole', id: 'regole', role: 'tabpanel' });
    if (stato.destra === 'scala') {
      corpo.append(el('p', { class: 'sotto' }, 'Il voto parte dal compito: 6 vuol dire "ha fatto quello che la tattica gli chiedeva". Vale anche il mezzo voto.'),
        el('dl', { class: 'scala' }, SCALA.flatMap(([v, t]) => [el('dt', {}, v), el('dd', {}, t)])),
        el('p', { class: 'sotto' }, 'Il voto del gioco è un\'altra cosa: conta gol, passaggi e contrasti, non la posizione tenuta in campo, ed è più generoso. Di solito sta tra 7 e 7,5.'));
    } else {
      const cerca = el('input', { type: 'search', placeholder: 'Cerca nel regolamento', 'aria-label': 'Cerca nel regolamento', value: stato.cercaRegole, oninput: (e) => { stato.cercaRegole = e.target.value; elencaRegole(corpo); } });
      testa.append(el('label', { class: 'cerca' }, icona('cerca'), cerca));
      elencaRegole(corpo, daAprire);
    }
    $('destra').replaceChildren(testa, corpo);
  }

  /** Un articolo: grassetto con **, paragrafi separati da una riga vuota, "ETICHETTA: valore" in elenco. */
  function testoRegola(testo, cercato) {
    const pezzi = (riga) => riga.split(/(\*\*[^*]+\*\*)/).filter(Boolean).map((x) => (/^\*\*/.test(x) ? el('strong', {}, evidenzia(x.slice(2, -2), cercato)) : evidenzia(x, cercato)));
    return testo.split(/\n{2,}/).map((par) => {
      const righe = par.split('\n').filter((r) => r.trim());
      if (righe.length > 1 && righe.every((r) => /^[^:*]{3,50}: \S/.test(r))) {
        return el('dl', { class: 'ruoli' }, righe.flatMap((r) => [el('dt', {}, evidenzia(r.slice(0, r.indexOf(':')), cercato)), el('dd', {}, evidenzia(r.slice(r.indexOf(':') + 2), cercato))]));
      }
      return el('p', {}, righe.flatMap((r, i) => [i > 0 && el('br'), ...pezzi(r)]));
    });
  }

  function evidenzia(testo, cercato) {
    if (!cercato) return testo;
    const dove = testo.toLowerCase().indexOf(cercato);
    if (dove < 0) return testo;
    return [testo.slice(0, dove), el('mark', {}, testo.slice(dove, dove + cercato.length)), evidenzia(testo.slice(dove + cercato.length), cercato)].flat();
  }

  function elencaRegole(corpo, daAprire) {
    const cercato = stato.cercaRegole.trim().toLowerCase();
    const trovati = articoli.filter((a) => !cercato || `${a.titolo}\n${a.testo.replace(/\*\*/g, '')}`.toLowerCase().includes(cercato));
    if (!trovati.length) { corpo.replaceChildren(el('p', { class: 'niente' }, 'Nessun articolo con queste parole.')); return; }
    corpo.replaceChildren(...trovati.map((a) => el('details', {
      class: `articolo${a === daAprire ? ' citato' : ''}`, open: cercato || a === daAprire || (!daAprire && !cercato && /^3\./.test(a.titolo)),
    }, el('summary', {}, evidenzia(a.titolo, cercato)), testoRegola(a.testo, cercato))));
    const citato = corpo.querySelector('.citato');
    if (citato) requestAnimationFrame(() => citato.scrollIntoView({ block: 'start' }));
  }

  function apriRegola(a) {
    if (!vista.regole) { vista.regole = true; disegnaTestata(); }
    stato.destra = 'regole';
    stato.cercaRegole = '';
    disegnaDestra(a);
    parte('destra');
  }

  // ---------------------------------------------------------------- dove siamo

  function rotta() {
    let h = '';
    try { h = decodeURIComponent(location.hash.slice(1)); } catch (e) { /* un indirizzo scritto a mano, a metà */ }
    const m = /^(partita|giocatore)\/(.+?)(?:@([\d.]+?)(?:\.(\d))?)?$/.exec(h);
    if (m) return { cosa: m[1], id: m[2], t: m[3] == null ? null : +m[3], video: +(m[4] || 0) };
    return { cosa: h === 'guida' ? 'guida' : 'rosa' };
  }

  const titoloFinestra = () => {
    document.title = rotta().cosa === 'rosa' ? 'MILANAC, gestionale delle partite' : `${($('centro').querySelector('h1') || {}).textContent || ''} · MILANAC`;
  };

  function disegnaCentro(nuovaPagina) {
    if (aperto) { aperto.smetti(); aperto.pezzo.chiudi(); aperto = null; }
    const r = rotta();
    const pezzi = r.cosa === 'giocatore' ? schedaGiocatore(r.id) : r.cosa === 'partita' ? paginaPartita(r.id, r.t, r.video) : r.cosa === 'guida' ? guida() : rosa();
    $('centro').replaceChildren(...[demo() && r.cosa !== 'guida' && el('p', { class: 'nastro' }, el('b', {}, 'Esempio. '), 'Giocatori, partite e voti qui sono inventati. ',
      vuota() ? el('a', { href: '#guida' }, 'Come si comincia') : el('button', { type: 'button', class: 'piccolo', onclick: () => { stato.esempio = null; disegna(); } }, 'Torna ai tuoi dati')), ...pezzi].filter(Boolean));
    titoloFinestra();
    if (nuovaPagina) { $('centro').scrollTop = posizioni.get(posto()) || 0; $('centro').focus({ preventScroll: true }); }
    segnaCorrente();
  }

  // Tornando indietro si ritrova il punto dov'eri. Alla rosa si torna sempre, anche dal collegamento.
  const posizioni = new Map();
  const posto = () => (rotta().cosa === 'rosa' ? 'rosa' : window.navigation && window.navigation.currentEntry ? window.navigation.currentEntry.key : '-');
  let postoOra = posto();

  function parte(quale) {
    $('colonne').dataset.parte = quale;
    for (const b of document.querySelectorAll('.schede button')) {
      if (b.dataset.parte === quale) b.setAttribute('aria-current', 'true'); else b.removeAttribute('aria-current');
    }
  }

  /** Rifà tutto; la pagina al centro resta com'è se c'è un pacchetto in lavorazione. */
  function disegna() { calcola(); disegnaTestata(); disegnaSinistra(); if (impegno()) aperto.rivedi(); else disegnaCentro(); disegnaDestra(); }

  // ---------------------------------------------------------------- file aggiunti e video cercati

  const SENZA_VOTI = 'non trovo i voti: si apre, ma non aggiorna le carte. Chiedi a Claude di rifarlo con il metodo analisi-partita.';
  /** Che cosa fare con un file che qui non si può aggiungere. */
  function perche(nome) {
    if (/\.(mp4|webm|mov|m4v|mkv|avi)$/i.test(nome)) return `${nome}: un filmato non si aggiunge da qui. Copialo nella cartella MILANAC, dentro Video, poi riapri il gestionale.`;
    if (/\.(docx?|odt|rtf|pages|pptx?|jpe?g|png|webp|heic)$/i.test(nome)) return `${nome}: qui serve un PDF. In Word scegli File, Salva con nome, PDF.`;
    return `${nome} non è un resoconto, una tattica, la rosa o un regolamento.`;
  }

  let avvisoSalva = null;
  /** Scrive nella cartella quello che sta solo qui. Va chiamata da un clic: solo così il browser accetta di chiedere. */
  async function salvaTutto() {
    if (avvisoSalva) { avvisoSalva.remove(); avvisoSalva = null; }
    try {
      if (!(await Chiavetta.cartella(false))) avviso('Nella finestra scegli la cartella MILANAC, quella accanto ad Apri MILANAC, e conferma.');
      if (await Chiavetta.salva(true)) avviso('Salvato nella cartella MILANAC. Da ora salvo da solo, finché questa finestra è aperta.');
    } catch (e) { avviso(Chiavetta.spiega(e), 'errore'); }
    disegnaTestata();
  }

  async function aggiungi(file) {
    for (const scelto of file) {
      let r = null;
      let f = null;
      try {
        r = await Chiavetta.riconosci(scelto);
        // Una copia in memoria: l'originale può essere spostato o riscritto prima di premere Salva.
        f = r && new File([await scelto.arrayBuffer()], scelto.name, { type: scelto.type, lastModified: scelto.lastModified });
      } catch (e) { /* illeggibile */ }
      if (!f) { avviso(perche(scelto.name), 'errore'); continue; }
      let tenuto = false;
      try { tenuto = await Chiavetta.tieni(f, r); } catch (e) { avviso(Chiavetta.spiega(e), 'errore'); }
      const dove = URL.createObjectURL(f);
      const voce = { percorso: `${r.cartella}/${f.name}`, indirizzo: dove, byte: f.size, data: Dati.scriviData(new Date(f.lastModified)) };
      if (r.cosa === 'resoconto') { if (r.analisi) veri.analisi.push({ ...r.analisi, pdf: dove }); veri.resoconti.push(voce); }
      if (r.cosa === 'tattica') veri.tattiche.push(voce);
      if (r.cosa === 'rosa') veri.rosa = r.rosa;
      if (r.cosa === 'regolamento') articoli = r.articoli;
      stato.esempio = null;
      const che = { resoconto: 'Resoconto aggiunto', tattica: 'Tattica aggiunta', rosa: 'Rosa aggiornata', regolamento: 'Regolamento cambiato' }[r.cosa];
      if (tenuto) avviso(`${che}. Il file è nella cartella ${r.cartella}.`);
      else if (Chiavetta.puoScrivere()) avviso(`${che}.`);
      else avviso(`${che}, ma solo finché questa finestra è aperta. Per tenerlo copia il file nella cartella MILANAC, dentro ${r.cartella}.`, 'errore');
      if (r.cosa === 'resoconto' && !r.analisi) avviso(`In ${f.name} ${SENZA_VOTI}`, 'errore');
      disegna();
      if (r.analisi) location.hash = `#partita/${encodeURIComponent(`a-${r.analisi.id}`)}`;
    }
    const n = Chiavetta.inAttesa();
    if (avvisoSalva) avvisoSalva.remove();
    avvisoSalva = n ? avviso(`${n > 1 ? `${n} file sono` : 'Il file è'} solo in questa finestra. Per ritrovarl${n > 1 ? 'i' : 'o'} la prossima volta salva nella cartella MILANAC.`, '', 'Salva', salvaTutto) : null;
  }

  async function cercaVideo() {
    try {
      const trovati = await Chiavetta.cercaVideo();
      if (!trovati) return;
      if (!trovati.length) { avviso('In quella cartella non ci sono video. Prova a scegliere la chiavetta intera.', 'errore'); return; }
      veri.video = trovati;
      stato.esempio = null;
      avviso(`${plurale(trovati.length, 'video trovato', 'video trovati')}. Questa ricerca vale finché la finestra è aperta.`);
      disegna();
    } catch (e) { avviso('Il browser non può leggere quella cartella. Prova a scegliere la cartella PS5 della chiavetta.', 'errore'); }
  }

  // ---------------------------------------------------------------- avvio

  $('mostra-regole').addEventListener('click', () => {
    if (matchMedia('(max-width: 1020px)').matches) { parte('destra'); return; }
    vista.regole = !vista.regole;
    ricorda();
    disegnaTestata();
  });
  $('apri-guida').addEventListener('click', () => { location.hash = '#guida'; parte('centro'); });
  $('importa').addEventListener('click', () => $('scegli-file').click());
  $('scegli-file').addEventListener('change', (e) => { aggiungi([...e.target.files]); e.target.value = ''; });
  $('salva').addEventListener('click', salvaTutto);
  document.querySelector('.schede').addEventListener('click', (e) => { const b = e.target.closest('button'); if (b) parte(b.dataset.parte); });
  let dovEra = location.hash;
  window.addEventListener('hashchange', () => {
    if (location.hash === dovEra) return;
    if (!siLascia()) { history.replaceState(null, '', dovEra || '#rosa'); postoOra = posto(); segnaCorrente(); return; }
    posizioni.set(postoOra, $('centro').scrollTop); // al centro c'è ancora la pagina di prima
    dovEra = location.hash;
    disegnaCentro(true);
    postoOra = posto();
    parte('centro');
  });
  window.addEventListener('beforeunload', (e) => { if (impegno() || Chiavetta.inAttesa()) e.preventDefault(); });

  let sopra = 0;
  const conFile = (e) => [...(e.dataTransfer ? e.dataTransfer.types : [])].includes('Files');
  window.addEventListener('dragenter', (e) => { if (conFile(e)) { sopra += 1; $('lascia').hidden = false; } });
  window.addEventListener('dragleave', (e) => { if (conFile(e)) { sopra -= 1; if (sopra <= 0) { sopra = 0; $('lascia').hidden = true; } } });
  window.addEventListener('dragover', (e) => { if (conFile(e)) e.preventDefault(); });
  window.addEventListener('drop', (e) => {
    if (!conFile(e)) return;
    e.preventDefault();
    sopra = 0;
    $('lascia').hidden = true;
    aggiungi([...e.dataTransfer.files]);
  });

  disegna();
  if (elenco.nuovi.length) avviso(`Presi dai Download: ${elenco.nuovi.join(', ')}.`);
  for (const r of veri.resoconti) if (elenco.nuovi.includes(Dati.nomeFile(r.percorso)) && !partitaDi(r)) avviso(`In ${Dati.nomeFile(r.percorso)} ${SENZA_VOTI}`, 'errore');
  if (window.MILANAC_ROSA && !veri.rosa) avviso('Il file della rosa non si legge. Scaricalo di nuovo dall\'app, poi riapri il gestionale.', 'errore');
  if (elenco.regolamento && !suo.length) avviso('Il file regolamento.txt non si legge: togli dal testo la barra subito dopo un asterisco, poi riapri il gestionale.', 'errore');
  else if (suo.some((a) => a.testo.includes('\uFFFD'))) avviso('Nel regolamento le lettere accentate si leggono male: in Blocco note usa Salva con nome e scegli la codifica UTF-8.', 'errore');
})();
