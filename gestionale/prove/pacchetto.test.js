/* Prove dei dati di una partita e del pacchetto di immagini per l'analisi.
     node --test gestionale/prove/pacchetto.test.js */
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const finta = require('./chiavetta_finta.js');
const { tmp, piena, apri, titolo, mai, filmato, scegli, apriPacchetto } = require('./pagina_attrezzi.js')(test);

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
  await p.locator('#salva').click();
  await p.waitForFunction(() => window.scritti['Dati/modifiche.json']);
  const testo = await p.evaluate(() => window.scritti['Dati/modifiche.json']);
  assert.ok(!testo.includes('*'), 'nessun asterisco: potrebbe chiudere il commento');
  assert.equal(JSON.parse(testo).video['ea sports fc 27_20261229214812.mp4'].avversario, 'Real <b>Joystick</b> */ `x`');
  assert.equal(await p.locator('#salva').isVisible(), false);
  // Dato il permesso una volta, le modifiche dopo vanno nella cartella da sole.
  await p.locator('#elenco .riga', { hasText: 'Real <b>Joystick' }).click();
  await p.locator('form.modulo [name=competizione]').fill('Coppa delle prove');
  await p.waitForFunction(() => window.scritti['Dati/modifiche.json'].includes('Coppa delle prove'));
  await p.locator('#salva').waitFor({ state: 'hidden' });
  await p.fine();
});

test('il pacchetto per l\'analisi: immagini, minuti, dati appena scritti e rosa', async () => {
  const p = await apri(piena, { prima: mai });
  await p.locator('#elenco .riga', { hasText: 'Video delle 21:48' }).click();
  // Scritti e subito "Prepara", senza salvare e senza aspettare.
  await p.locator('.modulo [name=squadra]').selectOption('milanac');
  await p.locator('.modulo [name=noi]').fill('3');
  await p.locator('.modulo [name=loro]').fill('1');
  await p.locator('.pacchetto [aria-label="Dal minuto"]').fill('0:10');
  await p.locator('.pacchetto [aria-label="Al minuto"]').fill('0:31');
  await p.locator('.pacchetto [aria-label^="Un\'immagine"]').selectOption('5');
  await p.locator('.modulo [name=avversario]').fill('Atletico Prova');
  await scegli(p, 'Prepara il pacchetto', filmato('EA SPORTS FC 27_20261229214812.mp4'));
  const link = p.locator('.pacchetto-esito a[download]');
  await link.waitFor({ timeout: 40000 });
  assert.equal(await link.getAttribute('download'), 'MILANAC analisi 2026-12-29 21.48.zip');
  assert.match(await p.locator('.pacchetto-esito blockquote').textContent(), /pacchetto di MILANAC - Atletico Prova del martedì 29 dicembre 2026/);
  const [nomi, scheda] = await apriPacchetto(p, link);
  assert.deepEqual(scheda.partita, { data: '2026-12-29T21:48', partita: null, squadra: 'milanac', avversario: 'Atletico Prova', risultato: { noi: 3, loro: 1 }, competizione: '' });
  assert.deepEqual(nomi.map((n) => n[0]), ['f_00010.00.webp', 'f_00015.00.webp', 'f_00020.00.webp', 'f_00025.00.webp', 'f_00030.00.webp', 'partita.json', 'LEGGIMI.txt']);
  assert.ok(nomi.slice(0, 5).every((n) => n[1] > 5000), 'immagini piene');
  assert.equal(scheda.larghezza, 1280);
  assert.equal(scheda.rosa.length, 15);
  assert.equal(scheda.rosa.find((g) => g.nome === 'Conti').gamertag, 'Conti_Regia');
  assert.equal(scheda.video, 'EA SPORTS FC 27_20261229214812.mp4');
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
  await apriPacchetto(p, link);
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
