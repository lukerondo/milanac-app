/* Prove della pagina in un browser vero, aperta da una cartella come sulla chiavetta.
     node --test gestionale/prove/pagina.test.js
   CANALE=msedge o chrome sceglie il browser; CHIAVETTA=X:\ usa una chiavetta già preparata da "Apri MILANAC". */
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { pathToFileURL } = require('url');
const finta = require('./chiavetta_finta.js');
const { chromium } = require('../strumenti/browser.js');

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'gestionale-'));
const python = process.platform === 'win32' ? 'python' : 'python3';
let browser;
let piena = process.env.CHIAVETTA;
const vuota = path.join(tmp, 'vuota');

test.before(async () => {
  browser = await chromium.launch({ channel: process.env.CANALE || undefined });
  if (!piena) { piena = path.join(tmp, 'pièna 1'); finta.crea(piena, { regolamento: true }); finta.comeAvvio(piena); }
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

test('chiavetta vuota: si vede l\'esempio, dichiarato', async () => {
  const p = await apri(vuota);
  assert.match(await p.locator('.nastro').textContent(), /^Esempio\. Giocatori, partite e voti qui sono inventati/);
  assert.equal(await p.locator('.tessera').count(), 15);
  assert.equal(await p.locator('#elenco .riga').count(), 8);
  await p.click('#apri-guida');
  await titolo(p, 'Come si usa');
  assert.equal(await p.locator('.guida > li').count(), 6);
  assert.equal(await p.evaluate(() => [document.scrollingElement.scrollTop, document.body.scrollTop, document.querySelector('.testata').getBoundingClientRect().top].join()), '0,0,0');
  await p.getByRole('button', { name: 'Torna ai tuoi dati' }).click();
  assert.match(await p.locator('.invito').textContent(), /Scarica la rosa per il gestionale/);
  await p.getByRole('button', { name: 'Guarda un esempio' }).click();
  assert.equal(await p.locator('.tessera').count(), 15);
  await p.fine();
});

test('chiavetta piena: filmati, resoconti, rosa e regolamento veri', async () => {
  const p = await apri(piena);
  assert.equal(await p.locator('.nastro').count(), 0, 'niente esempio');
  assert.match(await p.locator('#chiavetta').textContent(), /^3 video, 7 MB\. Liberi /);
  const righe = await p.locator('#elenco .riga-testo b').allTextContents();
  assert.ok(righe.includes('Video delle 21:48') && righe.includes('Vero Filmato') && righe.includes('Dinamo Pixel'), righe.join());
  assert.deepEqual(await p.locator('.mese h2').allTextContents(), ['Dicembre 20267', 'Novembre 20262']);
  assert.equal(await p.locator('#destra summary').first().textContent(), '1. Il nostro patto');
  assert.match(await p.locator('#destra').textContent(), /Rispetto prima di tutto, perché siamo/);
  await p.fill('#sinistra input[type=search]', 'novembre');
  assert.equal(await p.locator('#elenco .riga').count(), 2);
  await p.fill('#sinistra input[type=search]', 'pixel');
  assert.deepEqual(await p.locator('#elenco .riga-testo b').allTextContents(), ['Dinamo Pixel']);
  await p.fill('#sinistra input[type=search]', '');
  await p.getByRole('button', { name: /^Da analizzare/ }).click();
  assert.equal(await p.locator('#elenco .riga').count(), 2);
  await p.getByRole('tab', { name: /Resoconti/ }).click();
  assert.equal(await p.locator('#elenco .riga').count(), 7);
  await p.getByRole('tab', { name: /Tattiche/ }).click();
  assert.deepEqual(await p.locator('#elenco .riga-testo b').allTextContents(), ['4-2-3-1 dell\'inverno']);
  await p.fine();
});

test('dalla carta al voto, dal voto al punto del filmato', async () => {
  const p = await apri(piena);
  await p.locator('.tessera[aria-label^="Moretti"]').click();
  await titolo(p, 'Moretti');
  assert.equal(await p.locator('.giudizio').count(), 6);
  assert.match(await p.locator('.dati').textContent(), /Media voto7,3 su 10Partite con voto6Voto più alto8/);
  const vero = p.locator('.giudizio', { hasText: 'Vero Filmato' });
  await vero.locator('.momenti a').nth(1).click();
  await titolo(p, 'MILANAC 3-1 Vero Filmato');
  await p.waitForFunction(() => { const v = document.querySelector('.lettore video'); return v.readyState >= 1 && Math.abs(v.currentTime - 20) < 0.6; });
  await p.locator('.schemi .momenti a').first().click();
  await p.waitForFunction(() => { const v = document.querySelector('.lettore video'); return v.currentTime >= 3.9 && v.currentTime < 12; });
  // Dal voto all'articolo del regolamento; qui il regolamento è un altro e il 3 non c'è: nessun pulsante a vuoto.
  assert.equal(await p.locator('.citata').count(), 0);
  await p.goBack();
  await titolo(p, 'Moretti');
  // Un filmato che non è più sulla chiavetta: i voti restano, e lo si dice.
  await p.locator('.giudizio', { hasText: 'Dinamo Pixel' }).locator('h2 a').click();
  await titolo(p, 'MILANAC 3-1 Dinamo Pixel');
  assert.match(await p.locator('.problema').textContent(), /Il filmato non è sulla chiavetta/);
  await p.fine();
});

test('un nome di filmato pieno di segni si apre lo stesso', async () => {
  const p = await apri(piena);
  await p.locator('#elenco .riga', { hasText: 'dom 20 dic' }).click();
  await p.waitForFunction(() => document.querySelector('.lettore video').readyState >= 1);
  assert.equal(await p.locator('.problema').isVisible(), false);
  await p.fine();
});

test('i dati di una partita: si scrivono, si ritrovano, si salvano sulla chiavetta', async () => {
  // Una cartella MILANAC finta, scrivibile: la finestra vera di scelta non si può comandare da qui.
  const p = await apri(piena, { prima: () => {
    window.scritti = {};
    const cartella = (nome) => ({
      kind: 'directory', name: nome,
      getFileHandle: async (f, o) => {
        if (nome === 'chiavetta' || (!o && f !== 'Gestionale.html')) throw new DOMException('no', 'NotFoundError');
        return { createWritable: async () => ({ write: async (x) => { window.scritti[`${nome}/${f}`] = typeof x === 'string' ? x : x.size; }, close: async () => {} }) };
      },
      getDirectoryHandle: async (d) => cartella(d),
    });
    window.showDirectoryPicker = async () => cartella('chiavetta');
  } });
  await p.locator('#elenco .riga', { hasText: 'Video delle 21:48' }).click();
  const m = p.locator('form.modulo');
  await m.locator('[name=tipo]').selectOption('coppa');
  await m.locator('[name=squadra]').selectOption('futuro');
  await m.locator('[name=avversario]').fill('Real <b>Joystick</b> */ `x`');
  await m.locator('[name=noi]').fill('2');
  await m.getByRole('button', { name: 'Salva i dati' }).click();
  assert.match((await avvisi(p)).join(), /servono tutti e due i numeri/);
  await m.locator('[name=loro]').fill('2');
  await m.getByRole('button', { name: 'Salva i dati' }).click();
  await titolo(p, 'MILANAC FUTURO 2-2 Real <b>Joystick</b> */ `x`');
  await p.reload();
  assert.ok(await p.locator('#elenco .riga', { hasText: 'Real <b>Joystick' }).isVisible(), 'resta dopo aver riaperto');
  await p.locator('#salva').click();
  await p.waitForFunction(() => window.scritti['Dati/modifiche.json']);
  const testo = await p.evaluate(() => window.scritti['Dati/modifiche.json']);
  assert.ok(!testo.includes('*'), 'nessun asterisco: potrebbe chiudere il commento');
  assert.equal(JSON.parse(testo).video['ea sports fc 27_20261229214812.mp4'].avversario, 'Real <b>Joystick</b> */ `x`');
  assert.equal(await p.locator('#salva').isVisible(), false);
  await p.fine();
});

test('il pacchetto per l\'analisi: immagini, minuti e rosa', async () => {
  const p = await apri(piena, { prima: mai });
  await p.locator('#elenco .riga', { hasText: 'Video delle 21:48' }).click();
  await p.locator('.pacchetto [aria-label="Dal minuto"]').fill('0:10');
  await p.locator('.pacchetto [aria-label="Al minuto"]').fill('0:31');
  await p.locator('.pacchetto [aria-label^="Un\'immagine"]').selectOption('5');
  // Playwright su Linux non sa scegliere un file in una cartella con gli accenti: qui se ne usa una semplice.
  const filmato = path.join(tmp, 'EA SPORTS FC 27_20261229214812.mp4');
  fs.copyFileSync(path.join(finta.ESEMPIO, 'partita.mp4'), filmato);
  const scelta = p.waitForEvent('filechooser');
  await p.getByRole('button', { name: 'Prepara il pacchetto' }).click();
  await (await scelta).setFiles(filmato);
  const link = p.locator('.pacchetto-esito a[download]');
  await link.waitFor({ timeout: 40000 });
  assert.equal(await link.getAttribute('download'), 'MILANAC analisi 2026-12-29 21.48.zip');
  const [scaricato] = await Promise.all([p.waitForEvent('download'), link.click()]);
  const zip = path.join(tmp, 'pacchetto.zip');
  await scaricato.saveAs(zip);
  const py = 'import zipfile,sys,json;z=zipfile.ZipFile(sys.argv[1]);assert z.testzip() is None;print(json.dumps([[i.filename,i.file_size] for i in z.infolist()]));print(json.dumps(json.loads(z.read("partita.json"))))';
  const [nomi, scheda] = execFileSync(python, ['-I', '-c', py, zip]).toString().trim().split(/\r?\n/).map((r) => JSON.parse(r));
  assert.deepEqual(nomi.map((n) => n[0]), ['f_00010.00.webp', 'f_00015.00.webp', 'f_00020.00.webp', 'f_00025.00.webp', 'f_00030.00.webp', 'partita.json', 'LEGGIMI.txt']);
  assert.ok(nomi.slice(0, 5).every((n) => n[1] > 5000), 'immagini piene');
  assert.equal(scheda.larghezza, 1280);
  assert.equal(scheda.rosa.length, 15);
  assert.equal(scheda.rosa.find((g) => g.nome === 'Conti').gamertag, 'Conti_Regia');
  assert.equal(scheda.video, 'EA SPORTS FC 27_20261229214812.mp4');
  // Un file che non è un filmato: lo si dice con parole semplici.
  const falso = path.join(tmp, 'falso.mp4');
  fs.writeFileSync(falso, 'non sono un video');
  const di2 = p.waitForEvent('filechooser');
  await p.getByRole('button', { name: 'Prepara il pacchetto' }).click();
  await (await di2).setFiles(falso);
  await p.locator('.pacchetto-esito .male').waitFor();
  assert.match(await p.locator('.pacchetto-esito').textContent(), /non riesce a leggere questo filmato/);
  await p.fine();
});

test('file aggiunti a mano: resoconto, tattica, rosa, regolamento, e uno sbagliato', async () => {
  const p = await apri(vuota, { prima: mai });
  const rosa = path.join(tmp, 'Rosa MILANAC 2026-12-29.json');
  fs.writeFileSync(rosa, JSON.stringify(finta.laRosa()));
  const reg = path.join(tmp, 'regole.txt');
  fs.writeFileSync(reg, '# 1. Solo questo\n\nPuntuali.');
  const no = path.join(tmp, 'altro.json');
  fs.writeFileSync(no, '{"a":1}');
  await p.setInputFiles('#scegli-file', [rosa, reg, no, path.join(finta.ESEMPIO, 'Tattica 4-2-3-1 di esempio.pdf'), path.join(finta.ESEMPIO, 'Resoconto MILANAC 2026-12-28 21.45 Dinamo Pixel.pdf')]);
  await p.waitForFunction(() => document.querySelectorAll('#avvisi .avviso').length >= 5);
  const testi = (await avvisi(p)).join('\n');
  assert.match(testi, /Rosa aggiornata, ma solo finché questa finestra è aperta\. Per tenerlo copia il file nella cartella MILANAC, dentro Rosa\./);
  assert.match(testi, /altro\.json non è un resoconto, una tattica, la rosa o un regolamento/);
  await titolo(p, 'MILANAC 3-1 Dinamo Pixel');
  assert.equal(await p.locator('#destra summary').count(), 1);
  assert.equal(await p.locator('.nastro').count(), 0);
  await p.fine();
});

test('una rosa rovinata non blocca il resto', async () => {
  const p = await apri(piena, { prima: () => { Object.defineProperty(window, 'MILANAC_ROSA', { get: () => function r() { /*{"tipo":"milanac-ro*/ }, set() {} }); } });
  assert.match((await avvisi(p)).join(), /Il file della rosa non si legge/);
  assert.ok(await p.locator('.tessera').count() >= 15, 'i giocatori con un voto si vedono lo stesso');
  await p.fine();
});

test('ogni larghezza: niente che esce, niente scritte minuscole', async () => {
  for (const [largo, alto] of [[1920, 1080], [1366, 768], [1024, 768], [800, 900], [390, 800]]) {
    const p = await apri(vuota, { largo, alto });
    for (const dove of ['#rosa', '#giocatore/e08', '#partita/a-2026-12-28-2145', '#partita/v-ea sports fc 27_20261229214812.mp4', '#guida']) {
      await p.evaluate((h) => { location.hash = h; }, dove);
      await p.waitForTimeout(60);
      const guai = await p.evaluate(() => {
        const visto = (e) => e.getClientRects().length && !e.closest('.solo-voce,.nascosto,.carta,video');
        const elenco = [];
        for (const c of document.querySelectorAll('.colonna')) if (visto(c) && c.scrollWidth > c.clientWidth + 1) elenco.push(`${c.id} scorre di lato`);
        for (const e of document.querySelectorAll('body *')) {
          if (!visto(e)) continue;
          const r = e.getBoundingClientRect();
          if (r.width && r.right > innerWidth + 1) elenco.push(`${e.tagName}.${e.className} esce`);
          if ([...e.childNodes].some((n) => n.nodeType === 3 && n.data.trim()) && parseFloat(getComputedStyle(e).fontSize) < 13) elenco.push(`"${e.textContent.slice(0, 20)}" è piccola`);
        }
        return elenco.slice(0, 4);
      });
      assert.deepEqual(guai, [], `${largo} ${dove}`);
    }
    await p.fine();
  }
});

test('la pagina non parla con internet', async () => {
  const p = await apri(piena);
  const fuori = [];
  p.on('request', (r) => { if (!/^(file|data|blob):/.test(r.url())) fuori.push(r.url()); });
  await p.reload();
  const esito = await p.evaluate(() => fetch('https://example.com').then(() => 'passata', () => 'bloccata'));
  assert.equal(esito, 'bloccata');
  assert.deepEqual(fuori, []);
  p.errori = p.errori.filter((e) => !/Content Security Policy|Refused to connect|violates/.test(e));
  await p.fine();
});
