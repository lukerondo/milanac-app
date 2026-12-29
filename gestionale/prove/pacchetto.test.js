/* Prove dei dati di una partita e del pacchetto di immagini per l'analisi.
     node --test gestionale/prove/pacchetto.test.js */
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const finta = require('./chiavetta_finta.js');
const { tmp, piena, apri, titolo, avvisi, mai, cartellaFinta, scritto, filmato, scegli, apriPacchetto } = require('./pagina_attrezzi.js')(test);

test('i dati di una partita: si scrivono, si ritrovano, si salvano sulla chiavetta', async () => {
  const p = await apri(piena, { prima: cartellaFinta });
  await p.click('.squadre button:nth-child(2)'); // si guarda il MILANAC: la partita del Futuro resta aperta lo stesso
  await p.locator('#elenco .riga', { hasText: 'Video delle 21:48' }).click();
  const m = p.locator('form.modulo');
  await p.locator('.pacchetto [aria-label="Al minuto"]').fill('0:31');
  assert.match(await p.locator('.dentro').textContent(), /mancano la squadra, il tipo di partita e l'avversario/);
  await m.locator('[name=tipo]').selectOption('coppa');
  await m.locator('[name=squadra]').selectOption('futuro');
  await m.locator('[name=avversario]').fill('Real <b>Joystick</b> */ `x`');
  await m.locator('[name=noi]').fill('2');
  assert.match(await m.locator('[role=status]').textContent(), /tutti e due i numeri/);
  await m.locator('[name=loro]').fill('2');
  assert.equal(await m.locator('[role=status]').textContent(), 'Salvato.');
  await titolo(p, 'MILANAC FUTURO 2-2 Real <b>Joystick</b> */ `x`');
  assert.equal(await p.locator('.pacchetto [aria-label="Al minuto"]').inputValue(), '0:31', 'il resto della pagina non si tocca');
  assert.match(await p.locator('.dentro').textContent(), /^Nel pacchetto: le immagini, MILANAC FUTURO 2-2 Real .* e i nomi di 15 giocatori/);
  await p.click('.squadre button:nth-child(1)');
  await p.reload();
  assert.ok(await p.locator('#elenco .riga', { hasText: 'Real <b>Joystick' }).isVisible(), 'resta dopo aver riaperto');
  // Mentre questa finestra era aperta un altro PC ha scritto le sue: restano tutte.
  await p.evaluate(() => window.disco.set('Dati/modifiche.json', new File([JSON.stringify({ video: {
    'altro.mp4': { avversario: 'Da un altro PC', quando: '2026-12-29T20:00:00.000Z' },
    'ea sports fc 27_20261229214812.mp4': { avversario: 'Vecchio', quando: '2020-01-01T00:00:00.000Z' },
  } })], 'modifiche.json')));
  await p.locator('#salva').click();
  await p.locator('#salva').waitFor({ state: 'hidden' });
  const testo = await scritto(p, 'Dati/modifiche.json');
  assert.ok(!testo.includes('*'), 'nessun asterisco: potrebbe chiudere il commento');
  assert.equal(JSON.parse(testo).video['ea sports fc 27_20261229214812.mp4'].avversario, 'Real <b>Joystick</b> */ `x`');
  assert.equal(JSON.parse(testo).video['altro.mp4'].avversario, 'Da un altro PC');
  // Dato il permesso una volta, le modifiche dopo vanno nella cartella da sole.
  await p.locator('#elenco .riga', { hasText: 'Real <b>Joystick' }).click();
  await p.locator('form.modulo [name=competizione]').fill('Coppa delle prove');
  await p.waitForFunction(async () => (await window.disco.get('Dati/modifiche.json').text()).includes('Coppa delle prove'));
  await p.locator('#salva').waitFor({ state: 'hidden' });
  await p.fine();
});

test('i file aggiunti si salvano con un clic, e non coprono quelli che ci sono', async () => {
  const p = await apri(piena, { prima: cartellaFinta });
  const file = (cartella, nome, testo) => {
    const dir = path.join(tmp, cartella);
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, nome), testo);
    return path.join(dir, nome);
  };
  await p.evaluate(() => { window.disco.set('Tattiche/Tattica.pdf', new File(['%PDF la prima'], 'Tattica.pdf')); window.disco.set('Regolamento/regolamento.txt', new File(['# 1. Prima'], 'regolamento.txt')); });
  await p.setInputFiles('#scegli-file', [file('due', 'Tattica.pdf', '%PDF la seconda'), file('due', 'regole nuove.txt', '# 1. Dopo')]);
  // Dopo la finestra di scelta il browser non lascia chiedere altro: serve un clic, e lo si dice.
  const avviso = p.locator('.avviso', { hasText: '2 file sono solo in questa finestra' });
  await avviso.waitFor();
  assert.equal(await p.locator('#salva').textContent(), 'Salva 2 file');
  assert.equal(await p.evaluate(() => window.scelte), 0);
  fs.rmSync(path.join(tmp, 'due'), { recursive: true }); // gli originali nel frattempo spariscono
  await avviso.getByRole('button', { name: 'Salva' }).click();
  await p.locator('.avviso', { hasText: 'Salvato nella cartella MILANAC' }).waitFor();
  assert.deepEqual(await Promise.all(['Tattiche/Tattica.pdf', 'Tattiche/Tattica (2).pdf', 'Regolamento/regolamento.txt', 'Regolamento/regolamento di prima.txt'].map((n) => scritto(p, n))),
    ['%PDF la prima', '%PDF la seconda', '# 1. Dopo', '# 1. Prima']);
  assert.equal(await p.locator('#salva').isVisible(), false);
  // Da qui in poi va da sola; lo stesso file due volte non si ripete.
  await p.setInputFiles('#scegli-file', [file('due', 'Tattica.pdf', '%PDF la seconda'), file('tre', 'Tattica.pdf', '%PDF la terza')]);
  await p.waitForFunction(() => window.disco.has('Tattiche/Tattica (3).pdf'));
  assert.equal(await p.evaluate(() => window.disco.size), 5);
  // Chiavetta piena o tolta: parole in italiano, il file resta in attesa e la cartella si può scegliere di nuovo.
  await p.evaluate(() => { window.guasto = 'QuotaExceededError'; });
  await p.setInputFiles('#scegli-file', file('due', 'Altra.pdf', '%PDF altra'));
  await p.locator('.avviso.errore', { hasText: 'controlla che non sia piena o protetta' }).waitFor();
  assert.doesNotMatch((await avvisi(p)).join(' '), /broken|gesture|not found/);
  await p.evaluate(() => { window.guasto = null; });
  await p.locator('#salva').click();
  await p.waitForFunction(() => window.disco.has('Tattiche/Altra.pdf'));
  assert.equal(await p.evaluate(() => window.scelte), 2);
  await p.fine();
});

test('il pacchetto per l\'analisi: immagini, minuti, dati appena scritti e rosa', async () => {
  const p = await apri(piena, { prima: mai });
  await p.locator('#elenco .riga', { hasText: 'Video delle 21:48' }).click();
  // Scritti e subito "Prepara", senza salvare e senza aspettare.
  await p.locator('.modulo [name=squadra]').selectOption('milanac');
  await p.locator('.modulo [name=noi]').fill('3');
  await p.locator('.modulo [name=loro]').fill('1');
  // Un numero da solo sono minuti, e si vede.
  await p.locator('.pacchetto [aria-label="Al minuto"]').fill('16');
  await p.locator('.pacchetto [aria-label="Dal minuto"]').fill('0:10');
  assert.equal(await p.locator('.pacchetto [aria-label="Al minuto"]').inputValue(), '16:00');
  await p.locator('.pacchetto [aria-label="Al minuto"]').fill('0:31');
  await p.locator('.pacchetto [aria-label^="Un\'immagine"]').selectOption('5');
  await p.locator('.modulo [name=avversario]').fill('Atletico Prova');
  await scegli(p, 'Prepara il pacchetto', filmato('EA SPORTS FC 27_20261229214812.mp4'));
  const link = p.locator('.pacchetto-esito a[download]');
  await link.waitFor({ timeout: 40000 });
  assert.equal(await link.getAttribute('download'), 'MILANAC analisi 2026-12-29 21.48.zip');
  assert.match(await p.locator('.pacchetto-esito blockquote').textContent(), /pacchetto di MILANAC - Atletico Prova di martedì 29 dicembre 2026/);
  const [nomi, scheda] = await apriPacchetto(p, link);
  assert.deepEqual(scheda.partita, { data: '2026-12-29T21:48', partita: null, squadra: 'milanac', avversario: 'Atletico Prova', risultato: { noi: 3, loro: 1 }, competizione: '' });
  assert.deepEqual(nomi.map((n) => n[0]), ['f_00010.00.webp', 'f_00015.00.webp', 'f_00020.00.webp', 'f_00025.00.webp', 'f_00030.00.webp', 'partita.json', 'LEGGIMI.txt']);
  assert.ok(nomi.slice(0, 5).every((n) => n[1] > 5000), 'immagini piene');
  assert.equal(scheda.larghezza, 1280);
  assert.equal(scheda.rosa.length, 15);
  assert.equal(scheda.rosa.find((g) => g.nome === 'Conti').gamertag, 'Conti_Regia');
  assert.equal(scheda.video, 'EA SPORTS FC 27_20261229214812.mp4');
  assert.equal(scheda.id, '2026-12-29-2148');
  // Un file che non è un filmato: lo si dice con parole semplici.
  const falso = path.join(tmp, 'falso.mp4');
  fs.writeFileSync(falso, 'non sono un video');
  await scegli(p, 'Prepara il pacchetto', falso);
  await p.getByRole('button', { name: 'Usa quello che ho scelto' }).click();
  await p.locator('.pacchetto-esito .male').waitFor();
  assert.match(await p.locator('.pacchetto-esito').textContent(), /non riesce a leggere questo filmato/);
  await p.fine();
});

test('il filmato di un\'altra partita si ferma prima, uno rinominato no', async () => {
  const p = await apri(piena, { prima: mai });
  await p.locator('#elenco .riga', { hasText: 'Video delle 21:48' }).click();
  await p.locator('.pacchetto [aria-label="Al minuto"]').fill('0:06');
  const altro = path.join(tmp, 'EA SPORTS FC 27_20261229221530.mp4');
  fs.writeFileSync(altro, 'un altro filmato');
  await scegli(p, 'Prepara il pacchetto', altro);
  const esito = p.locator('.pacchetto-esito');
  assert.match(await esito.textContent(), /Non è il filmato di questa partita.*221530\.mp4.*214812\.mp4/);
  assert.equal(await esito.locator('progress').count(), 0, 'non parte da solo');
  await scegli(p, 'Scegli di nuovo', filmato('la mia partita.mp4')); // stesso peso: è lo stesso filmato
  await esito.locator('a[download]').waitFor({ timeout: 40000 });
  const [, scheda] = await apriPacchetto(p, esito.locator('a[download]'));
  assert.equal(scheda.video, 'EA SPORTS FC 27_20261229214812.mp4', 'il nome resta quello della chiavetta');
  await p.fine();
});

test('il pacchetto a metà non si perde senza chiedere', async () => {
  const p = await apri(piena, { prima: mai });
  const chieste = [];
  let risposta = false;
  p.on('dialog', (d) => { chieste.push(d.message()); if (risposta) d.accept(); else d.dismiss(); });
  await p.locator('#elenco .riga', { hasText: 'Video delle 21:48' }).click();
  await titolo(p, 'Video delle 21:48');
  await p.locator('.pacchetto [aria-label^="Un\'immagine"]').selectOption('1');
  await scegli(p, 'Prepara il pacchetto', filmato('EA SPORTS FC 27_20261229214812.mp4'));
  await p.locator('.pacchetto-esito progress').waitFor();
  // Scrivere i dati, cambiare squadra o aggiungere un file non lo disturba.
  await p.locator('.modulo [name=avversario]').fill('Atletico Prova');
  await p.click('.squadre button:nth-child(3)');
  await p.setInputFiles('#scegli-file', path.join(finta.ESEMPIO, 'Tattica 4-2-3-1 di esempio.pdf'));
  await p.locator('.avviso', { hasText: 'Tattica aggiunta' }).waitFor();
  await p.click('.marchio');
  await p.waitForFunction(() => location.hash.startsWith('#partita'));
  assert.match(chieste[0], /Sto ancora preparando il pacchetto/);
  const link = p.locator('.pacchetto-esito a[download]');
  await link.waitFor({ timeout: 60000 });
  await p.click('.marchio');
  await p.waitForFunction(() => location.hash.startsWith('#partita'));
  assert.match(chieste[1], /pronto ma non l'hai ancora salvato/);
  const [, scheda] = await apriPacchetto(p, link);
  assert.equal(scheda.partita.avversario, 'Atletico Prova', 'scritto mentre si preparava');
  await p.click('.marchio');
  await titolo(p, 'La rosa');
  assert.equal(chieste.length, 2, 'una volta salvato si esce senza domande');
  // Chi conferma esce, e il lavoro si ferma.
  await p.click('.squadre button:nth-child(1)');
  await p.locator('#elenco .riga', { hasText: 'Atletico Prova' }).click();
  await scegli(p, 'Prepara il pacchetto', filmato('EA SPORTS FC 27_20261229214812.mp4'));
  await p.locator('.pacchetto-esito progress').waitFor();
  risposta = true;
  await p.click('.marchio');
  await titolo(p, 'La rosa');
  await p.fine();
});

test('i dati corretti a pacchetto pronto finiscono nel pacchetto', async () => {
  const p = await apri(piena, { prima: mai });
  await p.locator('#elenco .riga', { hasText: 'Video delle 21:48' }).click();
  await p.locator('.pacchetto [aria-label="Al minuto"]').fill('0:12');
  await scegli(p, 'Prepara il pacchetto', filmato('EA SPORTS FC 27_20261229214812.mp4'));
  const link = p.locator('.pacchetto-esito a[download]');
  const frase = p.locator('.pacchetto-esito blockquote');
  const cambiati = p.locator('.pacchetto-esito .cambiati');
  await link.waitFor({ timeout: 40000 });
  assert.match(await frase.textContent(), /pacchetto di una nostra partita di martedì/);
  // Chi riapre la finestra del filmato e poi ci ripensa ritrova il pacchetto dov'era.
  const scelta = p.waitForEvent('filechooser');
  await p.getByRole('button', { name: 'Prepara il pacchetto' }).click();
  await scelta;
  assert.ok(await link.isVisible());
  // Scritto e subito salvato: conta l'ultima versione.
  await p.locator('.modulo [name=squadra]').selectOption('futuro');
  await p.locator('.modulo [name=avversario]').fill('Virtus Prova');
  let [, scheda] = await apriPacchetto(p, link);
  assert.deepEqual([scheda.partita.squadra, scheda.partita.avversario, scheda.rosa.length], ['futuro', 'Virtus Prova', 15]);
  assert.match(await frase.textContent(), /pacchetto di MILANAC FUTURO - Virtus Prova di martedì/);
  assert.equal(await cambiati.isVisible(), false, 'non era ancora stato salvato');
  // Corretto dopo averlo salvato: lo dice, e il file nuovo ha un altro nome.
  await p.locator('.modulo [name=noi]').fill('4');
  await p.locator('.modulo [name=loro]').fill('0');
  await cambiati.waitFor();
  assert.equal(await link.getAttribute('download'), 'MILANAC analisi 2026-12-29 21.48 corretto.zip');
  assert.equal(await p.locator('.pacchetto-esito .salvato').count(), 0);
  [, scheda] = await apriPacchetto(p, link);
  assert.deepEqual(scheda.partita.risultato, { noi: 4, loro: 0 });
  assert.equal(await cambiati.isVisible(), false);
  await p.fine();
});
