/* Una chiavetta finta per le prove: il gestionale con dentro filmati, resoconti e tattiche inventati. */
'use strict';
const fs = require('fs');
const path = require('path');
const Dati = require('../chiavetta/MILANAC/app/dati.js');

const RADICE = path.resolve(__dirname, '../chiavetta');
const ESEMPIO = path.join(RADICE, 'MILANAC/app/esempio');
const PS5 = path.join('PS5', 'CREATE', 'Video Clips', 'EA SPORTS FC 27');

/** Copia il gestionale in [dove] e ci mette i file. Restituisce i percorsi utili. */
function crea(dove, { resoconti = true, rosa = true, regolamento = false } = {}) {
  fs.rmSync(dove, { recursive: true, force: true });
  fs.cpSync(RADICE, dove, { recursive: true });
  const m = path.join(dove, 'MILANAC');
  for (const d of ['Dati', 'Resoconti', 'Tattiche', 'Rosa', 'Regolamento', 'Video']) fs.mkdirSync(path.join(m, d), { recursive: true });
  const video = path.join(dove, PS5);
  fs.mkdirSync(video, { recursive: true });
  const filmato = path.join(ESEMPIO, 'partita.mp4');
  fs.copyFileSync(filmato, path.join(video, 'EA SPORTS FC 27_20261229214812.mp4'));
  fs.copyFileSync(filmato, path.join(video, 'EA SPORTS FC 27_20261130221030.mp4'));
  // Nomi che romperebbero uno script scritto alla buona.
  fs.copyFileSync(filmato, path.join(m, 'Video', "Finale dell'anno `${1+1}` 100% & più, 2026-12-20.mp4"));
  fs.writeFileSync(path.join(video, 'EA SPORTS FC 27_20261228000000.mp4'), ''); // copia fallita: vuota
  fs.writeFileSync(path.join(video, '._EA SPORTS FC 27_20261229214812.mp4'), 'briciola del Mac');
  if (resoconti) {
    for (const f of fs.readdirSync(ESEMPIO)) if (/^Resoconto.*\.pdf$/.test(f)) fs.copyFileSync(path.join(ESEMPIO, f), path.join(m, 'Resoconti', f));
    fs.writeFileSync(path.join(m, 'Resoconti', 'Resoconto MILANAC 2026-11-30 22.10 Vero Filmato.pdf'), conVideo());
  }
  fs.copyFileSync(path.join(ESEMPIO, 'Tattica 4-2-3-1 di esempio.pdf'), path.join(m, 'Tattiche', "4-2-3-1 dell'inverno.pdf"));
  if (rosa) fs.writeFileSync(path.join(m, 'Rosa', 'Rosa MILANAC 2026-12-29.json'), JSON.stringify(laRosa()));
  if (regolamento) fs.writeFileSync(path.join(m, 'Regolamento', 'regolamento.txt'), '# 1. Il nostro patto\r\n\r\n**Rispetto** prima di tutto, perché siamo una squadra.\r\n\r\n# 2. Orari\r\n\r\nAlle 21:30 `puntuali`, $10 di multa.\r\n');
  return { dove, m, video };
}

/** Un resoconto legato a un filmato che sulla chiavetta c'è, dentro a un PDF ridotto all'osso. */
function conVideo() {
  const { analisi } = require('../strumenti/esempio/dati.js');
  const a = { ...analisi[0], esempio: undefined, id: '2026-11-30-vero', data: '2026-11-30T22:10', avversario: 'Vero Filmato', video: [{ file: 'EA SPORTS FC 27_20261130221030.mp4', inizio: 0 }] };
  return `%PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n${Dati.righePerPdf(a).join('\n')}\nstartxref\n9\n%%EOF\n`;
}

function laRosa() {
  const { rosa } = require('../strumenti/esempio/dati.js');
  return { tipo: 'milanac-rosa', versione: 1, creata: '2026-12-29T10:00', giocatori: rosa };
}

/** Quello che "Apri MILANAC" scrive su Windows, rifatto qui per provare la pagina anche altrove. */
function comeAvvio(dove, { nuovi = [] } = {}) {
  const m = path.join(dove, 'MILANAC');
  const righe = [];
  const giro = (dir, tipo, poi) => {
    if (!fs.existsSync(dir)) return;
    for (const f of fs.readdirSync(dir, { withFileTypes: true })) {
      const p = path.join(dir, f.name);
      if (f.isDirectory()) giro(p, tipo, poi);
      else if (tipo.test(f.name)) {
        const s = fs.statSync(p);
        righe.push(`${s.size}|29/12/2026 22:05|E:\\${path.relative(dove, p).split(path.sep).join('\\')}`);
        if (poi) poi(p);
      }
    }
  };
  righe.push('@radice E:\\', '@libero 64424509440');
  if (fs.existsSync(path.join(m, 'Regolamento/regolamento.txt'))) righe.push('@regolamento');
  righe.push('@video');
  giro(dove, /\.(mp4|webm|mov|m4v|mkv)$/i);
  righe.push('@resoconti');
  giro(path.join(m, 'Resoconti'), /\.pdf$/i, (p) => righe.push(...fs.readFileSync(p, 'latin1').split('\n').filter((r) => r.startsWith(Dati.SEGNO))));
  righe.push('@tattiche');
  giro(path.join(m, 'Tattiche'), /\.pdf$/i);
  righe.push('@nuovi', ...nuovi);
  const impacca = (nome, testo) => `window.${nome}=function(){/*\r\n${testo}\r\n*/};\r\n`;
  fs.writeFileSync(path.join(m, 'Dati/elenco.js'), impacca('MILANAC_CARTELLA', righe.join('\r\n')));
  const altri = [['rosa.js', 'MILANAC_ROSA', path.join(m, 'Rosa', 'Rosa MILANAC 2026-12-29.json')], ['modifiche.js', 'MILANAC_MODIFICHE', path.join(m, 'Dati/modifiche.json')],
    ['regolamento.js', 'MILANAC_REGOLAMENTO_SUO', path.join(m, 'Regolamento/regolamento.txt')]];
  for (const [f, nome, da] of altri) if (fs.existsSync(da)) fs.writeFileSync(path.join(m, 'Dati', f), impacca(nome, fs.readFileSync(da, 'utf8')));
}

/** Legge i file scritti in Dati come farebbe la pagina. */
function leggiDati(dove) {
  const w = {};
  const dati = path.join(dove, 'MILANAC/Dati');
  for (const f of ['elenco.js', 'rosa.js', 'modifiche.js', 'regolamento.js']) {
    const p = path.join(dati, f);
    // eslint-disable-next-line no-new-func
    if (fs.existsSync(p)) new Function('window', fs.readFileSync(p, 'utf8'))(w);
  }
  return {
    cartella: Dati.leggiCartella(Dati.testoDi(w.MILANAC_CARTELLA)), rosa: Dati.testoDi(w.MILANAC_ROSA),
    modifiche: Dati.testoDi(w.MILANAC_MODIFICHE), regolamento: Dati.testoDi(w.MILANAC_REGOLAMENTO_SUO),
  };
}

module.exports = { crea, comeAvvio, leggiDati, laRosa, conVideo, PS5, ESEMPIO, RADICE };
