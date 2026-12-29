/* Gli attrezzi delle prove della pagina: un browser vero, una chiavetta piena e una vuota.
   CANALE=msedge o chrome sceglie il browser; CHIAVETTA=X:\ usa una chiavetta già preparata da "Apri MILANAC". */
'use strict';
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { pathToFileURL } = require('url');
const finta = require('./chiavetta_finta.js');
const { chromium } = require('../strumenti/browser.js');

module.exports = (test) => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'gestionale-'));
  const python = process.platform === 'win32' ? 'python' : 'python3';
  const piena = process.env.CHIAVETTA || path.join(tmp, 'pièna 1');
  const vuota = path.join(tmp, 'vuota');
  let browser;

  test.before(async () => {
    browser = await chromium.launch({ channel: process.env.CANALE || undefined });
    if (!process.env.CHIAVETTA) { finta.crea(piena, { regolamento: true }); finta.comeAvvio(piena); }
    fs.cpSync(finta.RADICE, vuota, { recursive: true });
  });
  test.after(async () => { await browser.close(); fs.rmSync(tmp, { recursive: true, force: true }); });

  /** Apre la pagina e raccoglie gli errori: alla fine non ce ne devono essere. */
  async function apri(dove, { largo = 1366, alto = 768, prima, vai = '' } = {}) {
    const c = await browser.newContext({ viewport: { width: largo, height: alto }, acceptDownloads: true, reducedMotion: 'reduce' });
    const p = await c.newPage();
    p.errori = [];
    p.on('pageerror', (e) => p.errori.push(e.message));
    p.on('console', (m) => { if (m.type() === 'error' && !/ERR_FILE_NOT_FOUND/.test(m.text())) p.errori.push(m.text()); });
    if (prima) await p.addInitScript(prima);
    await p.goto(pathToFileURL(path.join(dove, 'MILANAC/Gestionale.html')).href + vai);
    await p.evaluate(() => document.fonts.ready.then(() => true));
    p.fine = async () => { assert.deepEqual(p.errori, []); await c.close(); };
    return p;
  }
  /** Aspetta che al centro ci sia quel titolo: cliccando cambia l'indirizzo, e la pagina segue un attimo dopo. */
  const titolo = (p, testo) => p.waitForFunction((t) => (document.querySelector('#centro h1') || {}).textContent === t, testo, { timeout: 8000 });
  const avvisi = (p) => p.locator('#avvisi .avviso').allTextContents();
  const mai = () => { delete window.showDirectoryPicker; };

  /** Una cartella MILANAC finta, scrivibile: la finestra vera di scelta non si può comandare da qui.
      window.disco è quello che contiene ("Dati/modifiche.json" → File); window.guasto fa fallire le scritture.
      Come nel browser vero, senza un clic appena fatto la scelta è rifiutata. */
  const cartellaFinta = () => {
    window.disco = new Map();
    window.scelte = 0;
    const cartella = (via) => ({
      kind: 'directory',
      getFileHandle: async (f, o) => {
        const k = via + f;
        if (k !== 'Gestionale.html' && !window.disco.has(k) && !(o && o.create)) throw new DOMException('not found', 'NotFoundError');
        return {
          getFile: async () => window.disco.get(k),
          createWritable: async () => {
            if (window.guasto) throw new DOMException('broken', window.guasto);
            const pezzi = [];
            return { write: async (x) => { pezzi.push(x); }, close: async () => { window.disco.set(k, new File(pezzi, f)); } };
          },
        };
      },
      getDirectoryHandle: async (d) => cartella(`${via}${d}/`),
    });
    const chiavetta = { getFileHandle: async () => { throw new DOMException('not found', 'NotFoundError'); }, getDirectoryHandle: async () => cartella('') };
    window.showDirectoryPicker = async () => {
      if (!navigator.userActivation.isActive) throw new DOMException('Must be handling a user gesture', 'SecurityError');
      window.scelte += 1;
      return chiavetta;
    };
  };
  /** Che cosa c'è scritto in un file della cartella finta. */
  const scritto = (p, nome) => p.evaluate((n) => (window.disco.has(n) ? window.disco.get(n).text() : null), nome);

  /** Un filmato in una cartella semplice: Playwright su Linux non ne sceglie uno in una cartella con gli accenti. */
  function filmato(nome) {
    const f = path.join(tmp, nome);
    if (!fs.existsSync(f)) fs.copyFileSync(path.join(finta.ESEMPIO, 'partita.mp4'), f);
    return f;
  }
  async function scegli(p, tasto, file) {
    const scelta = p.waitForEvent('filechooser');
    await p.getByRole('button', { name: tasto }).click();
    await (await scelta).setFiles(file);
  }
  /** I nomi delle immagini di un pacchetto scaricato e il contenuto di partita.json. */
  async function apriPacchetto(p, link) {
    const [scaricato] = await Promise.all([p.waitForEvent('download'), link.click()]);
    const zip = path.join(tmp, 'pacchetto.zip');
    await scaricato.saveAs(zip);
    const py = 'import zipfile,sys,json;z=zipfile.ZipFile(sys.argv[1]);assert z.testzip() is None;print(json.dumps([[i.filename,i.file_size] for i in z.infolist()]));print(json.dumps(json.loads(z.read("partita.json"))))';
    return execFileSync(python, ['-I', '-c', py, zip]).toString().trim().split(/\r?\n/).map((r) => JSON.parse(r));
  }

  return { tmp, piena, vuota, apri, titolo, avvisi, mai, cartellaFinta, scritto, filmato, scegli, apriPacchetto };
};
