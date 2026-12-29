/* Prove di "Apri MILANAC.bat" su un Windows vero (su altri sistemi si saltano).
   Il disco è una cartella con una lettera sua (subst): per lo script è come una chiavetta. */
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync, execSync, spawn, spawnSync } = require('child_process');
const finta = require('./chiavetta_finta.js');

const windows = process.platform === 'win32';
const prova = (nome, f) => test(nome, { skip: !windows && 'solo su Windows' }, f);
const LETTERA = 'X:';
const base = path.join(os.tmpdir(), 'chiavetta');
const scaricati = windows && (/REG_\w+\s+(.+?)\s*$/m.exec(execSync('reg query "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Shell Folders" /v "{374DE290-123F-4565-9164-39C4925E467B}"').toString()) || [])[1];

/** Come fs.cpSync, che su Windows sbaglia le cartelle con le lettere accentate (Node 22). */
function copia(da, a) {
  if (!fs.existsSync(a)) fs.mkdirSync(a, { recursive: true }); // mkdir sulla radice di un disco dà errore
  for (const v of fs.readdirSync(da, { withFileTypes: true })) {
    if (v.isDirectory()) copia(path.join(da, v.name), path.join(a, v.name));
    else fs.copyFileSync(path.join(da, v.name), path.join(a, v.name));
  }
}

/** Doppio clic su "Apri MILANAC", senza aprire il browser. */
function avvia(cartella, ambiente = {}) {
  const inizio = Date.now();
  const r = spawnSync(`"${path.join(cartella, 'Apri MILANAC.bat')}"`, { shell: true, env: { ...process.env, MILANAC_PROVA: '1', ...ambiente }, input: '', encoding: 'utf8', timeout: 60000 });
  return { ...r, durata: Date.now() - inizio };
}

test.before(() => {
  if (!windows) return;
  finta.crea(base, { regolamento: true });
  try { execFileSync('subst', [LETTERA, '/d'], { stdio: 'ignore' }); } catch (e) { /* non c'era */ }
  execFileSync('subst', [LETTERA, base]);
  fs.mkdirSync(scaricati, { recursive: true });
});

prova('elenca filmati, resoconti, tattiche, rosa e regolamento', () => {
  const r = avvia(`${LETTERA}\\`);
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.equal(r.stderr.trim(), '');
  console.log(`avvio in ${r.durata} ms`);
  const d = finta.leggiDati(base);
  const c = d.cartella;
  console.log(`una riga: ${/^\d+\|.*$/m.exec(fs.readFileSync(path.join(base, 'MILANAC/Dati/elenco.js'), 'utf8'))[0]}`);
  assert.equal(c.radice, 'X:\\');
  assert.ok(c.libero > 1e6, `spazio libero: ${c.libero}`);
  assert.deepEqual(c.video.map((v) => v.percorso).sort(), [
    "../MILANAC/Video/Finale dell'anno `${1+1}` 100% & più, 2026-12-20.mp4",
    '../PS5/CREATE/Video Clips/EA SPORTS FC 27/EA SPORTS FC 27_20261130221030.mp4',
    '../PS5/CREATE/Video Clips/EA SPORTS FC 27/EA SPORTS FC 27_20261229214812.mp4',
  ]);
  assert.ok(c.video.every((v) => v.byte > 1e6), 'il peso');
  assert.ok(c.video.every((v) => v.data && Math.abs(new Date(v.data) - Date.now()) < 2 * 864e5), `le date di questo Windows si capiscono: ${c.video[0].data}`);
  assert.equal(c.resoconti.length, 7);
  assert.equal(c.analisi.length, 7, 'i dati di tutti i resoconti');
  assert.deepEqual(c.tattiche.map((v) => v.percorso), ["../MILANAC/Tattiche/4-2-3-1 dell'inverno.pdf"]);
  assert.deepEqual(JSON.parse(d.rosa).giocatori.length, 15);
  assert.match(d.regolamento, /Rispetto\*\* prima di tutto, perché siamo[\s\S]*`puntuali`, \$10/);
  assert.equal(c.regolamento, true);
  assert.deepEqual(fs.readdirSync(path.join(base, 'MILANAC/Dati')).sort(), ['elenco.js', 'regolamento.js', 'rosa.js'], 'nessun file di passaggio lasciato in giro');
});

prova('prende dai Download solo i file nostri, una volta sola', () => {
  const res = 'Resoconto MILANAC 2026-12-29 21.48 Prova & Co.pdf';
  fs.writeFileSync(path.join(scaricati, res), finta.conVideo());
  fs.writeFileSync(path.join(scaricati, 'Rosa MILANAC 2026-12-30.json'), JSON.stringify({ ...finta.laRosa(), giocatori: finta.laRosa().giocatori.slice(0, 3) }));
  fs.writeFileSync(path.join(scaricati, 'bolletta.pdf'), '%PDF-1.4 privata');
  assert.equal(avvia(`${LETTERA}\\`).status, 0);
  let d = finta.leggiDati(base);
  assert.deepEqual(d.cartella.nuovi.sort(), [res, 'Rosa MILANAC 2026-12-30.json']);
  assert.equal(d.cartella.resoconti.length, 8);
  assert.equal(JSON.parse(d.rosa).giocatori.length, 3, 'vale la rosa più recente');
  assert.ok(fs.existsSync(path.join(scaricati, res)), 'nei Download resta tutto');
  assert.ok(!fs.existsSync(path.join(base, 'MILANAC/Resoconti/bolletta.pdf')));
  assert.equal(avvia(`${LETTERA}\\`).status, 0);
  d = finta.leggiDati(base);
  assert.deepEqual(d.cartella.nuovi, [], 'la seconda volta non c\'è niente di nuovo');
  assert.equal(d.cartella.resoconti.length, 8);
  // Rifatto e scaricato con lo stesso nome: vale il più recente.
  const dopo = new Date(Date.now() + 60000);
  fs.writeFileSync(path.join(scaricati, res), `${finta.conVideo()}% seconda versione\n`);
  fs.utimesSync(path.join(scaricati, res), dopo, dopo);
  assert.equal(avvia(`${LETTERA}\\`).status, 0);
  assert.deepEqual(finta.leggiDati(base).cartella.nuovi, [res]);
  assert.match(fs.readFileSync(path.join(base, 'MILANAC/Resoconti', res), 'latin1'), /seconda versione/);
  fs.unlinkSync(path.join(scaricati, res));
  fs.unlinkSync(path.join(scaricati, 'Rosa MILANAC 2026-12-30.json'));
  fs.unlinkSync(path.join(scaricati, 'bolletta.pdf'));
  fs.unlinkSync(path.join(base, 'MILANAC/Rosa/Rosa MILANAC 2026-12-30.json'));
});

prova('le modifiche salvate dalla pagina tornano alla pagina', () => {
  const m = { video: { 'a.mp4': { avversario: 'Perché \u002a/ `no` ${1}', quando: '2026-12-29T10:00:00Z' } } };
  fs.writeFileSync(path.join(base, 'MILANAC/Dati/modifiche.json'), JSON.stringify(m, null, 1).replace(/\*/g, '\\u002a'));
  assert.equal(avvia(`${LETTERA}\\`).status, 0);
  assert.deepEqual(JSON.parse(finta.leggiDati(base).modifiche), m);
  fs.unlinkSync(path.join(base, 'MILANAC/Dati/modifiche.json'));
});

prova('in una sottocartella con nomi difficili trova lo stesso i filmati della PS5', () => {
  const sotto = path.join(base, 'Il club, più (nuovo) & bello!');
  copia(path.join(base, 'MILANAC'), path.join(sotto, 'MILANAC'));
  fs.copyFileSync(path.join(base, 'Apri MILANAC.bat'), path.join(sotto, 'Apri MILANAC.bat'));
  const r = avvia(`${LETTERA}\\Il club, più (nuovo) & bello!`);
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const c = finta.leggiDati(sotto).cartella;
  assert.equal(c.radice, 'X:\\Il club, più (nuovo) & bello!\\');
  assert.deepEqual(c.video.map((v) => v.percorso).sort(), [
    "../MILANAC/Video/Finale dell'anno `${1+1}` 100% & più, 2026-12-20.mp4",
    'X:\\PS5\\CREATE\\Video Clips\\EA SPORTS FC 27\\EA SPORTS FC 27_20261130221030.mp4',
    'X:\\PS5\\CREATE\\Video Clips\\EA SPORTS FC 27\\EA SPORTS FC 27_20261229214812.mp4',
  ]);
  assert.equal(c.analisi.length, 8);
  fs.rmSync(sotto, { recursive: true });
});

prova('sul PC, in una cartella qualunque, trova i filmati della chiavetta inserita e quelli registrati lì', () => {
  const pc = 'C:\\MILANAC sul PC';
  copia(finta.RADICE, pc);
  fs.mkdirSync(path.join(pc, 'MILANAC/Video'), { recursive: true });
  fs.copyFileSync(path.join(finta.ESEMPIO, 'partita.mp4'), path.join(pc, 'MILANAC/Video/2026-12-29 21-48-12.mp4'));
  const r = avvia(pc);
  assert.equal(r.status, 0, r.stdout + r.stderr);
  console.log(`avvio dal PC in ${r.durata} ms`);
  const c = finta.leggiDati(pc).cartella;
  assert.equal(c.radice, 'C:\\MILANAC sul PC\\');
  assert.deepEqual(c.video.map((v) => v.percorso).sort(), [
    '../MILANAC/Video/2026-12-29 21-48-12.mp4',
    'X:\\PS5\\CREATE\\Video Clips\\EA SPORTS FC 27\\EA SPORTS FC 27_20261130221030.mp4',
    'X:\\PS5\\CREATE\\Video Clips\\EA SPORTS FC 27\\EA SPORTS FC 27_20261229214812.mp4',
  ]);
  // Una lettera che Windows ha per una cartella di rete si salta: con il PC che la offre spento ferma tutto.
  execFileSync('reg', ['add', 'HKCU\\Network\\X', '/f'], { stdio: 'ignore' });
  try {
    assert.equal(avvia(pc).status, 0);
    assert.deepEqual(finta.leggiDati(pc).cartella.video.map((v) => v.percorso), ['../MILANAC/Video/2026-12-29 21-48-12.mp4']);
  } finally { execFileSync('reg', ['delete', 'HKCU\\Network\\X', '/f'], { stdio: 'ignore' }); }
  fs.rmSync(pc, { recursive: true });
});

prova('se un\'altra finestra sta già leggendo la aspetta, ma non per sempre', () => {
  const lista = path.join(base, 'MILANAC/Dati/elenco.tmp');
  // L'altra finestra tiene aperto l'elenco per un po', poi lo toglie come fa l'avvio quando ha finito.
  for (const [secondi, minimo, massimo] of [[3, 3000, 7500], [30, 7500, 20000]]) {
    const altra = spawn(process.execPath, ['-e', `const fs = require('fs'); const f = fs.openSync(process.argv[1], 'w'); setTimeout(() => { fs.closeSync(f); fs.unlinkSync(process.argv[1]); }, ${secondi * 1000});`, lista]);
    while (!fs.existsSync(lista)) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 50);
    const r = avvia(`${LETTERA}\\`);
    altra.kill();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /Sto gia' leggendo i video in un'altra finestra/);
    assert.doesNotMatch(r.stdout, /Non riesco a scrivere/);
    assert.ok(r.durata > minimo && r.durata < massimo, `occupata per ${secondi} s, avvio in ${r.durata} ms`);
    fs.rmSync(lista, { recursive: true, force: true, maxRetries: 20, retryDelay: 100 });
  }
});

prova('su un disco exFAT vero, anche quando è pieno fino all\'ultimo', () => {
  const tmp = fs.realpathSync.native(os.tmpdir()); // senza nomi accorciati, tipo RUNNER~1
  const disco = path.join(tmp, 'chiavetta.vhdx');
  const comandi = path.join(tmp, 'diskpart.txt');
  fs.writeFileSync(comandi, [`create vdisk file="${disco}" maximum=64 type=expandable`, 'attach vdisk', 'create partition primary', 'format fs=exfat quick label=MILANAC', 'assign letter=V'].join('\r\n'));
  const nuovo = spawnSync('diskpart', ['/s', comandi], { encoding: 'utf8' });
  assert.equal(nuovo.status, 0, nuovo.stdout);
  try {
    copia(base, 'V:\\');
    let r = avvia('V:\\');
    assert.equal(r.status, 0, r.stdout + r.stderr);
    console.log(`avvio da exFAT in ${r.durata} ms`);
    const { cartella } = finta.leggiDati('V:\\');
    assert.equal(cartella.radice, 'V:\\');
    const [suoi, altri] = [false, true].map((x) => cartella.video.filter((v) => v.percorso.startsWith(LETTERA) === x).length);
    assert.deepEqual([suoi, altri], [3, 2], 'i filmati di questo disco, e quelli della PS5 sull\'altro');
    assert.ok(cartella.resoconti.length >= 7);
    assert.equal(cartella.analisi.length, cartella.resoconti.length);
    assert.ok(cartella.libero > 1e6 && cartella.libero < 64 * 1024 * 1024, `spazio libero: ${cartella.libero}`);
    const prima = fs.readFileSync('V:\\MILANAC\\Dati\\elenco.js', 'utf8');
    // Si riempie davvero, un pezzo sempre più piccolo alla volta.
    const f = fs.openSync('V:\\tappo.bin', 'w');
    for (let n = 4 * 1024 * 1024; n >= 512;) { try { fs.writeSync(f, Buffer.alloc(n)); } catch (e) { n /= 2; } }
    fs.closeSync(f);
    r = avvia('V:\\');
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /Non riesco a scrivere nella cartella MILANAC/);
    assert.equal(fs.readFileSync('V:\\MILANAC\\Dati\\elenco.js', 'utf8'), prima, 'resta l\'ultimo elenco buono');
  } finally {
    // Senza coprire con un altro errore quello della prova; e senza lasciare filmati in giro per le prove dopo.
    try { fs.rmSync('V:\\PS5', { recursive: true, force: true }); } catch (e) { console.log(e.message); }
    const via = spawnSync('powershell', ['-NoProfile', '-Command', `Dismount-DiskImage -ImagePath '${disco}' | Out-Null`], { encoding: 'utf8' });
    if (via.stderr) console.log(via.stderr);
    try { fs.rmSync(disco, { force: true }); } catch (e) { console.log(e.message); }
  }
});

prova('una chiavetta che non si può scrivere si apre con l\'ultimo elenco', () => {
  const dati = path.join(base, 'MILANAC', 'Dati');
  const prima = fs.readFileSync(path.join(dati, 'elenco.js'), 'utf8');
  execFileSync('icacls', [dati, '/deny', '*S-1-1-0:(OI)(CI)(W,D,DC)'], { stdio: 'ignore' });
  try {
    const r = avvia(`${LETTERA}\\`);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /Non riesco a scrivere nella cartella MILANAC/);
    assert.equal(fs.readFileSync(path.join(dati, 'elenco.js'), 'utf8'), prima);
  } finally {
    execFileSync('icacls', [dati, '/remove:d', '*S-1-1-0'], { stdio: 'ignore' });
  }
});

prova('aperto da dentro allo zip spiega che cosa fare', () => {
  const solo = path.join(os.tmpdir(), 'solo il bat');
  fs.mkdirSync(solo, { recursive: true });
  fs.copyFileSync(path.join(base, 'Apri MILANAC.bat'), path.join(solo, 'Apri MILANAC.bat'));
  const r = avvia(solo);
  assert.equal(r.status, 1);
  assert.match(r.stdout, /Prima estrai tutto lo zip/);
});
