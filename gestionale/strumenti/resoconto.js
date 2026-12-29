#!/usr/bin/env node
/* Dall'analisi di una partita (JSON) al resoconto in PDF.

     node gestionale/strumenti/resoconto.js analisi.json [cartella]
     node gestionale/strumenti/resoconto.js leggi "Resoconto MILANAC ….pdf" > analisi.json

   Controlla l'analisi (voti da 1 a 10, perché di 5 righe al massimo, minuti, ruoli) e la confronta con
   partita.json, se sta nella stessa cartella. Poi disegna il PDF con Chromium e in fondo ci scrive i dati:
   così il gestionale legge i voti dallo stesso file che si manda ai giocatori, e "leggi" li ricava da lì
   per correggerli. */
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const { pathToFileURL } = require('url');
const Dati = require('../chiavetta/MILANAC/app/dati.js');

const APP = path.resolve(__dirname, '../chiavetta/MILANAC/app');
const file = (p) => pathToFileURL(path.join(APP, p)).href;
const sicuro = (t) => String(t == null ? '' : t).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

const SEGNI = {
  si: '<path d="m5 12.5 4.5 4.5L19 7.5"/>', parte: '<path d="M5 12h14"/>', no: '<path d="m6.5 6.5 11 11m0-11-11 11"/>',
};
const esito = (e, testo) => `<span class="esito ${e}"><svg viewBox="0 0 24 24">${SEGNI[e]}</svg>${testo}</span>`;
const momenti = (elenco) => (elenco && elenco.length
  ? `<p class="momenti">${elenco.map((m) => `<b>${m.video ? `video ${m.video + 1}, ` : ''}${Dati.tempo(m.t)}</b> ${sicuro(m.testo)}`).join('<i></i>')}</p>` : '');

const STILE = `
@font-face{font-family:Barlow;font-weight:400;src:url(${file('caratteri/Barlow-400.ttf')})}
@font-face{font-family:Barlow;font-weight:600;src:url(${file('caratteri/Barlow-600.ttf')})}
@font-face{font-family:Barlow;font-weight:700;src:url(${file('caratteri/Barlow-700.ttf')})}
@font-face{font-family:Oswald;font-weight:600;src:url(${file('caratteri/Oswald-600.ttf')})}
@font-face{font-family:Oswald;font-weight:700;src:url(${file('caratteri/Oswald-700.ttf')})}
@page{size:A4;margin:11mm 14mm 14mm}
*{box-sizing:border-box;margin:0;padding:0}
body{font:10.4pt/1.38 Barlow,sans-serif;color:#1b1b1d;-webkit-print-color-adjust:exact;print-color-adjust:exact}
h1,h2,h3{font-family:Oswald,sans-serif;font-weight:600;line-height:1.2}
.testa{display:grid;grid-template-columns:64px 1fr;gap:4px 18px;align-items:center;padding:14px 20px;border-radius:12px;background:#0b0b0c;color:#f5f1e6}
.testa img{width:64px;height:64px;grid-row:span 2}
.testa small{font-size:10.5pt;color:#e8c96a;font-weight:600}
.testa h1{font-size:23pt;font-weight:700}
.testa p{grid-column:1/-1;color:#c9c3b8;font-size:10.8pt;margin-top:6px}
h2{font-size:14.5pt;margin:15px 0 4px;break-after:avoid}
h2 small{font:400 10.5pt Barlow;color:#5d5a55;margin-left:10px}
.sotto{color:#5d5a55;font-size:10pt;margin-top:5px}
.schemi li{display:grid;grid-template-columns:104px 1fr;gap:12px;align-items:start;padding:6px 0;border-top:1px solid #dcd8cf;break-inside:avoid;list-style:none}
.schemi li:first-child{border-top:0}
.schemi b{font-weight:700}
.voti li{display:grid;grid-template-columns:52px 1fr;gap:14px;padding:7px 0;border-top:1px solid #dcd8cf;break-inside:avoid;list-style:none}
.voti li:first-child{border-top:0}
.voto{display:grid;place-items:center;height:37px;border-radius:9px;font:700 19pt/1 Oswald;background:#ece9e1}
.voto.buono{background:#dcefe4;color:#17683f}.voto.quasi{background:#fbead0;color:#855200}.voto.basso{background:#f9dcde;color:#a11c28}.voto.sv{font-size:13pt;color:#5d5a55}
.voti h3{display:flex;flex-wrap:wrap;align-items:baseline;gap:2px 12px;font-size:13pt}
.voti h3 small{font:600 10pt Barlow;color:#5d5a55}
.esito{display:inline-flex;align-items:center;gap:4px;font:600 10pt/1.4 Barlow;white-space:nowrap}
.esito svg{width:13px;height:13px;fill:none;stroke:currentColor;stroke-width:3.2;stroke-linecap:round;stroke-linejoin:round}
.esito.si{color:#17683f}.esito.parte{color:#855200}.esito.no{color:#a11c28}
.motivo{margin-top:1px}
.momenti{margin-top:2px;font-size:9.6pt;color:#45433f}.momenti b{font-weight:700;color:#7a5c12}.momenti i{display:inline-block;width:16px}
.fine{break-inside:avoid}
.scala{display:grid;grid-template-columns:repeat(4,1fr);gap:8px 18px;margin-top:6px;font-size:9.8pt}
.scala b{font:700 12pt Oswald;color:#7a5c12;margin-right:6px}
`;

function pagina(a) {
  const data = Dati.leggiData(a.data);
  const noi = Dati.SQUADRE[a.squadra];
  const titolo = a.avversario ? `${noi} ${a.risultato ? `${a.risultato.noi} - ${a.risultato.loro}` : '-'} ${a.avversario}` : `${noi}, ${Dati.TIPI[a.partita].toLowerCase()}`;
  const voti = [...a.voti].sort((x, y) => Dati.RUOLI.indexOf(x.ruolo) - Dati.RUOLI.indexOf(y.ruolo));
  const media = Dati.media(voti.filter((v) => v.voto != null).map((v) => v.voto));
  const riga = (v) => `<li><span class="voto ${Dati.fascia(v.voto)}">${Dati.voto(v.voto)}</span><div>
    <h3>${sicuro(v.nome)}<small>${v.ruolo}</small>${Dati.ESITI[v.compito] ? esito(v.compito, `Compito ${Dati.ESITI[v.compito].toLowerCase()}`) : ''}${v.certezza === 'bassa' ? '<small>Visto in pochi episodi</small>' : ''}${v.gioco == null ? '' : `<small>Per il gioco ${Dati.numero(v.gioco, 1)}</small>`}</h3>
    <p class="motivo">${sicuro(v.motivo)}</p>${momenti(v.momenti)}</div></li>`;
  return `<!doctype html><html lang="it"><meta charset="utf-8"><title>${sicuro(titolo)}, ${Dati.giornoLungo(data)}</title><style>${STILE}</style><body>
  <header class="testa"><img src="${file('immagini/stemma.png')}" alt=""><small>${a.esempio ? 'Resoconto di esempio: partita e giocatori inventati' : 'Resoconto della partita'}</small><h1>${sicuro(titolo)}</h1>
  <p>${sicuro([Dati.giornoLungo(data) + (Dati.haOra(data) ? `, ${Dati.ora(data)}` : ''), a.avversario ? Dati.TIPI[a.partita] : null, a.competizione, a.modulo && `modulo ${a.modulo}`].filter(Boolean).join('  ·  '))}</p></header>
  <h2>In breve</h2><p>${sicuro(a.sintesi)}</p>${a.tattica ? `<p class="sotto">Confrontata con: ${sicuro(a.tattica)}</p>` : ''}
  ${a.schemi && a.schemi.length ? `<h2>Schemi e strategie</h2><ul class="schemi">${a.schemi.map((s) => `<li>${esito(s.esito, Dati.ESITI[s.esito])}<div><b>${sicuro(s.nome)}</b>${s.nota ? `<br>${sicuro(s.nota)}` : ''}${momenti(s.momenti)}</div></li>`).join('')}</ul>` : ''}
  <h2>I voti<small>${media == null ? '' : `media squadra ${Dati.numero(media, 1)}`}</small></h2><ol class="voti">${voti.map(riga).join('')}</ol>
  <section class="fine"><h2>Come leggere i voti</h2><p>Si parte dal compito: 6 vuol dire "ha fatto quello che la tattica gli chiedeva". I minuti sono quelli del filmato.${voti.some((v) => v.gioco != null) ? ' "Per il gioco" è il voto di EA SPORTS FC, che non guarda la posizione tenuta in campo.' : ''}</p>
  <div class="scala"><span><b>9 - 10</b>decide la partita</span><span><b>8</b>molto sopra la media</span><span><b>7</b>buona prova</span><span><b>6</b>sufficiente</span><span><b>5</b>insufficiente</span><span><b>4</b>gravemente insufficiente</span><span><b>1 - 3</b>ruolo abbandonato</span><span><b>s.v.</b>visto troppo poco</span></div>
  <p class="sotto">${sicuro(a.limiti)} Il giudizio finale spetta al capitano.</p></section></body></html>`;
}

/** I dati in fondo al PDF: righe di commento, poi di nuovo la fine del file come la vuole il formato. */
function conDati(pdf, analisi) {
  const testo = pdf.toString('latin1');
  const fine = /startxref\s+(\d+)\s+%%EOF\s*$/.exec(testo);
  if (!fine) throw new Error('PDF senza fine riconoscibile');
  return Buffer.concat([pdf, Buffer.from(`\n${Dati.righePerPdf(analisi).join('\n')}\nstartxref\n${fine[1]}\n%%EOF\n`, 'latin1')]);
}

function nomeFile(a) {
  const d = Dati.leggiData(a.data);
  const quando = Dati.scriviData(d).replace('T', ' ').replace(':', '.');
  // Solo lettere semplici: il comando di Windows che rilegge i PDF inciampa sui nomi con altri alfabeti.
  const chi = (a.avversario || Dati.TIPI[a.partita]).normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Za-z0-9 .'()&+-]/g, ' ').replace(/\s+/g, ' ')
    .trim() || 'partita';
  return `Resoconto MILANAC ${quando} ${chi}.pdf`;
}

/** Che cosa non torna tra l'analisi e il pacchetto da cui viene: nomi e id scambiati, filmato, minuti. */
function confronta(a, scheda) {
  const errori = [];
  const nomi = new Map((scheda.rosa || []).map((g) => [g.id, g]));
  for (const v of nomi.size ? a.voti || [] : []) {
    const g = nomi.get(v.giocatore);
    const uguali = g && [g.nome, g.gamertag].filter(Boolean).some((n) => Dati.semplice(n) === Dati.semplice(v.nome));
    if (v.giocatore && !g) errori.push(`${v.nome}: l'id ${v.giocatore} non è nella rosa del pacchetto`);
    else if (g && !uguali) errori.push(`${v.nome}: l'id ${v.giocatore} nella rosa è di ${g.nome}`);
    else if (!v.giocatore && [...nomi.values()].some((x) => Dati.semplice(x.nome) === Dati.semplice(v.nome))) errori.push(`${v.nome}: è in rosa, manca il suo id in "giocatore"`);
  }
  const quale = (a.video || []).findIndex((v) => v.file === scheda.video);
  if (scheda.video && quale < 0) errori.push(`"video" non contiene il filmato del pacchetto: ${scheda.video}`);
  const tutti = [...(a.voti || []), ...(a.schemi || [])].flatMap((x) => (x.momenti || []).map((m) => [x.nome, m]));
  for (const [chi, m] of tutti) if (scheda.durata && (m.video || 0) === quale && m.t > scheda.durata) errori.push(`${chi}: ${Dati.tempo(m.t)} è oltre la fine del filmato (${Dati.tempo(scheda.durata)})`);
  if (scheda.id && a.id !== scheda.id) errori.push(`"id" deve restare ${scheda.id}: con un altro la partita comparirebbe due volte`);
  return errori;
}

async function crea(analisi, cartella, browser, scheda) {
  const errori = [...Dati.controlla(analisi), ...(scheda ? confronta(analisi, scheda) : [])];
  if (errori.length) throw new Error(`L'analisi non è a posto:\n- ${errori.join('\n- ')}`);
  const temporaneo = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'resoconto-')), 'pagina.html');
  fs.writeFileSync(temporaneo, pagina(analisi));
  const p = await browser.newPage({ viewport: { width: 688, height: 1000 } }); // 182 mm: la larghezza del testo in A4
  try {
    await p.goto(pathToFileURL(temporaneo).href);
    await p.emulateMedia({ media: 'print' });
    await p.evaluate(() => document.fonts.ready);
    const lunghi = await p.evaluate((massimo) => [...document.querySelectorAll('.motivo')].map((e) => {
      const r = document.createRange();
      r.selectNodeContents(e);
      return [e.closest('li').querySelector('h3').firstChild.textContent, new Set([...r.getClientRects()].map((x) => Math.round(x.top))).size];
    }).filter(([, righe]) => righe > massimo), Dati.RIGHE_MASSIME);
    if (lunghi.length) throw new Error(`Più di ${Dati.RIGHE_MASSIME} righe: ${lunghi.map(([n, r]) => `${n} ${r}`).join(', ')}`);
    const pdf = await p.pdf({
      preferCSSPageSize: true, printBackground: true, displayHeaderFooter: true, headerTemplate: '<span></span>',
      footerTemplate: '<div style="width:100%;padding:0 14mm;font:8pt Arial;color:#5d5a55;display:flex;justify-content:space-between"><span>MILANAC, resoconto preparato con Claude dalle immagini del filmato</span><span><span class="pageNumber"></span> di <span class="totalPages"></span></span></div>',
    });
    const uscita = path.join(cartella, nomeFile(analisi));
    fs.mkdirSync(cartella, { recursive: true });
    fs.writeFileSync(uscita, conDati(pdf, analisi));
    // La prova del nove: i dati si rileggono dal file appena scritto, come farà il gestionale.
    const riletti = Dati.leggiAnalisi([Dati.datiNelPdf(fs.readFileSync(uscita, 'latin1'))]);
    if (riletti.length !== 1 || riletti[0].voti.length !== analisi.voti.length) throw new Error('I dati nel PDF non si rileggono');
    return uscita;
  } finally {
    await p.close();
    fs.rmSync(path.dirname(temporaneo), { recursive: true, force: true });
  }
}

module.exports = { crea, nomeFile, conDati, pagina, confronta };

if (require.main === module) {
  const [, , origine, cartella = '.'] = process.argv;
  if (!origine) { console.error('Uso: node resoconto.js analisi.json [cartella], oppure: node resoconto.js leggi resoconto.pdf'); process.exit(2); }
  if (origine === 'leggi') {
    const dati = Dati.datiNelPdf(fs.readFileSync(cartella, 'latin1'));
    if (!dati) { console.error('In questo PDF non ci sono i dati dei voti'); process.exit(1); }
    console.log(JSON.stringify(JSON.parse(Buffer.from(dati, 'base64').toString('utf8')), null, 1));
    process.exit(0);
  }
  const pacchetto = path.join(path.dirname(path.resolve(origine)), 'partita.json');
  const scheda = fs.existsSync(pacchetto) ? JSON.parse(fs.readFileSync(pacchetto, 'utf8')) : null;
  (async () => {
    const { chromium } = require('./browser.js');
    const browser = await chromium.launch();
    try {
      const uscita = await crea(JSON.parse(fs.readFileSync(origine, 'utf8')), cartella, browser, scheda);
      console.log(`Scritto ${uscita} (${Math.round(fs.statSync(uscita).size / 1024)} KB)`);
    } finally { await browser.close(); }
  })().catch((e) => { console.error(e.message); process.exit(1); });
}
