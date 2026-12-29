#!/usr/bin/env node
/* Prepara l'esempio del gestionale: app/esempio.js, i resoconti e la tattica in PDF, il filmato.
   node gestionale/strumenti/esempio/crea.js [senza-filmato]        (serve ffmpeg per il filmato) */
'use strict';
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const { pathToFileURL } = require('url');
const { chromium } = require('../browser.js');
const { crea } = require('../resoconto.js');
const Dati = require('../../chiavetta/MILANAC/app/dati.js');
const esempio = require('./dati.js');

const APP = path.resolve(__dirname, '../../chiavetta/MILANAC/app');
const USCITA = path.join(APP, 'esempio');
const FPS = 15;
const DURATA = 70;

async function filmato(browser) {
  // Quattro pagine disegnano ognuna un pezzo; i pezzi si uniscono senza ricomprimere.
  const pezzi = await Promise.all([0, 1, 2, 3].map(async (n) => {
    const p = await browser.newPage({ viewport: { width: 1280, height: 720 } });
    await p.goto(pathToFileURL(path.join(__dirname, 'filmato.html')).href);
    await p.waitForFunction(() => window.carico);
    const uscita = path.join(USCITA, `pezzo${n}.mp4`);
    const ff = spawn('ffmpeg', ['-v', 'error', '-y', '-f', 'image2pipe', '-framerate', String(FPS), '-c:v', 'mjpeg', '-i', '-', '-c:v', 'libx264', '-preset', 'slow', '-crf', '27',
      '-pix_fmt', 'yuv420p', '-g', String(FPS), '-threads', '1', uscita], { stdio: ['pipe', 'inherit', 'inherit'] });
    const fine = new Promise((ok, no) => ff.on('close', (c) => (c ? no(new Error(`ffmpeg ${c}`)) : ok())));
    const tutti = FPS * DURATA;
    for (let i = Math.round((n * tutti) / 4); i < Math.round(((n + 1) * tutti) / 4); i += 1) {
      const jpg = await p.evaluate((t) => { pronto(t); return document.getElementById('c').toDataURL('image/jpeg', 0.93); }, i / FPS); // eslint-disable-line no-undef
      if (!ff.stdin.write(Buffer.from(jpg.slice(23), 'base64'))) await new Promise((ok) => ff.stdin.once('drain', ok));
    }
    ff.stdin.end();
    await fine;
    await p.close();
    return uscita;
  }));
  const lista = path.join(USCITA, 'pezzi.txt');
  fs.writeFileSync(lista, pezzi.map((p) => `file '${p}'`).join('\n'));
  await new Promise((ok, no) => spawn('ffmpeg', ['-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', lista, '-c', 'copy', '-movflags', '+faststart', path.join(USCITA, 'partita.mp4')], { stdio: 'inherit' })
    .on('close', (c) => (c ? no(new Error(`ffmpeg ${c}`)) : ok())));
  [...pezzi, lista].forEach((p) => fs.unlinkSync(p));
}

(async () => {
  fs.mkdirSync(USCITA, { recursive: true });
  for (const f of fs.readdirSync(USCITA)) if (f.endsWith('.pdf')) fs.unlinkSync(path.join(USCITA, f));
  const browser = await chromium.launch();
  try {
    const lavori = [];
    if (process.argv[2] !== 'senza-filmato') lavori.push(filmato(browser));
    const resoconti = [];
    for (const a of esempio.analisi) {
      const f = await crea(a, USCITA, browser);
      resoconti.push({ percorso: `app/esempio/${path.basename(f)}`, byte: fs.statSync(f).size, data: a.creata });
      a.pdf = `app/esempio/${path.basename(f)}`;
    }
    const p = await browser.newPage();
    await p.goto(pathToFileURL(path.join(__dirname, 'tattica.html')).href);
    await p.evaluate(() => document.fonts.ready);
    const tattica = path.join(USCITA, esempio.TATTICA);
    await p.pdf({ path: tattica, preferCSSPageSize: true, printBackground: true });
    await Promise.all(lavori);
    const dati = {
      video: esempio.video, resoconti, analisi: esempio.analisi, rosa: { giocatori: esempio.rosa },
      tattiche: [{ percorso: `app/esempio/${esempio.TATTICA}`, byte: fs.statSync(tattica).size, data: '2026-12-01T10:00' }],
    };
    fs.writeFileSync(path.join(APP, 'esempio.js'), `/* Scritto da strumenti/esempio/crea.js: giocatori, partite e voti inventati. */\nwindow.MILANAC_ESEMPIO = ${JSON.stringify(dati)};\n`);
    const letti = resoconti.map((r) => Dati.leggiAnalisi([Dati.datiNelPdf(fs.readFileSync(path.join(APP, '..', r.percorso), 'latin1'))]).length);
    console.log(`Esempio pronto: ${resoconti.length} resoconti (dati riletti: ${letti.join('')}), ${esempio.rosa.length} giocatori`);
  } finally { await browser.close(); }
})().catch((e) => { console.error(e); process.exit(1); });
